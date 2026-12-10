#!/bin/bash
# Deploy Lab3 pe o singură mașină AWS EC2 (docker compose), regiunea eu-north-1.
#   ./deploy/ec2.sh up      - creează security group, cheie SSH, mașina, pornește aplicația
#   ./deploy/ec2.sh stop    - OPREȘTE mașina (datele rămân; plătești doar discul)
#   ./deploy/ec2.sh start   - PORNEȘTE mașina oprită (IP-ul public se schimbă!)
#   ./deploy/ec2.sh status  - IP public, adresele serviciilor, test rapid
#   ./deploy/ec2.sh allow-my-ip - după ce ți s-a schimbat IP-ul: redeschide SSH (22), Consul UI (8500) și BookAPI (5032-5034) pentru IP-ul curent
#   ./deploy/ec2.sh down    - șterge mașina, security group-ul și cheia (oprește consumul)
# Cerințe: aws CLI autentificat (`aws login`).
set -euo pipefail
export MSYS_NO_PATHCONV=1   # Git Bash nu trebuie să transforme /dev/sda1 în cale Windows
AWS="${AWS:-/c/Program Files/Amazon/AWSCLIV2/aws.exe}"
R=eu-north-1; NAME=pad-lab4; TYPE=c7i-flex.large
KEY="$HOME/.ssh/$NAME.pem"
cd "$(dirname "$0")/.."
aws() { "$AWS" "$@"; }

instance_id() { aws ec2 describe-instances --region $R \
  --filters "Name=tag:Name,Values=$NAME" "Name=instance-state-name,Values=pending,running,stopping,stopped" \
  --query 'Reservations[].Instances[].InstanceId' --output text; }
public_ip() { aws ec2 describe-instances --instance-ids "$1" --region $R \
  --query 'Reservations[0].Instances[0].PublicIpAddress' --output text; }

case "${1:-}" in
up)
  [ -n "$(instance_id)" ] && { echo "Mașina există deja: $(instance_id)"; exit 0; }
  VPC=$(aws ec2 describe-vpcs --filters Name=isDefault,Values=true --region $R --query 'Vpcs[0].VpcId' --output text)
  MYIP=$(curl -s https://checkip.amazonaws.com | tr -d '\n')

  echo "== Security group"
  SG=$(aws ec2 describe-security-groups --filters Name=group-name,Values=$NAME --region $R \
       --query 'SecurityGroups[0].GroupId' --output text 2>/dev/null || true)
  if [ -z "$SG" ] || [ "$SG" = "None" ]; then
    SG=$(aws ec2 create-security-group --group-name $NAME --description "PAD Lab4" --vpc-id "$VPC" \
         --region $R --query GroupId --output text)
    aws ec2 authorize-security-group-ingress --group-id "$SG" --region $R --ip-permissions \
      "IpProtocol=tcp,FromPort=22,ToPort=22,IpRanges=[{CidrIp=$MYIP/32,Description=ssh-eu}]" \
      "IpProtocol=tcp,FromPort=9000,ToPort=9000,IpRanges=[{CidrIp=0.0.0.0/0,Description=proxy}]" \
      "IpProtocol=tcp,FromPort=5032,ToPort=5034,IpRanges=[{CidrIp=$MYIP/32,Description=bookapi}]" \
      "IpProtocol=tcp,FromPort=8500,ToPort=8500,IpRanges=[{CidrIp=$MYIP/32,Description=consul-ui}]" >/dev/null
  fi

  echo "== Cheie SSH ($KEY)"
  if ! aws ec2 describe-key-pairs --key-names $NAME --region $R >/dev/null 2>&1; then
    mkdir -p "$HOME/.ssh"
    aws ec2 create-key-pair --key-name $NAME --region $R --query KeyMaterial --output text > "$KEY"
    chmod 600 "$KEY"
  fi

  echo "== Mașina $TYPE (Ubuntu 24.04, disc 30 GB)"
  AMI=$(aws ec2 describe-images --region $R --owners 099720109477 \
        --filters "Name=name,Values=ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*" "Name=state,Values=available" \
        --query 'sort_by(Images,&CreationDate)[-1].ImageId' --output text)
  ID=$(aws ec2 run-instances --region $R --image-id "$AMI" --instance-type $TYPE --key-name $NAME \
       --security-group-ids "$SG" --user-data "file://deploy/ec2-userdata.sh" \
       --block-device-mappings 'DeviceName=/dev/sda1,Ebs={VolumeSize=30,VolumeType=gp3}' \
       --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=$NAME}]" \
       --query 'Instances[0].InstanceId' --output text)
  aws ec2 wait instance-running --instance-ids "$ID" --region $R
  IP=$(public_ip "$ID")
  echo "Mașina $ID rulează, IP: $IP"
  echo "Aplicația se construiește pe mașină (5-10 min). Verifică: ./deploy/ec2.sh status"
  ;;
status)
  ID=$(instance_id); [ -z "$ID" ] && { echo "Nu există mașină."; exit 0; }
  STATE=$(aws ec2 describe-instances --instance-ids "$ID" --region $R --query 'Reservations[0].Instances[0].State.Name' --output text)
  if [ "$STATE" != "running" ]; then echo "Instanță: $ID   stare: $STATE (pornește-o cu: ./deploy/ec2.sh start)"; exit 0; fi
  IP=$(public_ip "$ID")
  echo "Instanță: $ID   IP public: $IP"
  echo "  Proxy:    http://$IP:9000/api/book"
  echo "  BookAPI1: http://$IP:5032/api/book"
  echo "  BookAPI2: http://$IP:5033/api/book"
  echo "  BookAPI3: http://$IP:5034/api/book"
  echo "  Consul:   http://$IP:8500"
  CODE=$(curl -s -m 10 -o /dev/null -w "%{http_code}" "http://$IP:9000/api/book" || true)
  if [ "$CODE" = "200" ]; then echo "Test proxy: OK (HTTP 200)"
  else echo "Test proxy: încă nu răspunde (cod: ${CODE:-fără răspuns}); dacă mașina tocmai a pornit, așteaptă 1-2 minute"; fi
  ;;
stop)
  ID=$(instance_id); [ -z "$ID" ] && { echo "Nu există mașină."; exit 1; }
  aws ec2 stop-instances --instance-ids "$ID" --region $R >/dev/null
  aws ec2 wait instance-stopped --instance-ids "$ID" --region $R && echo "Mașina e oprită (datele rămân)."
  ;;
start)
  ID=$(instance_id); [ -z "$ID" ] && { echo "Nu există mașină. Folosește: $0 up"; exit 1; }
  aws ec2 start-instances --instance-ids "$ID" --region $R >/dev/null
  aws ec2 wait instance-running --instance-ids "$ID" --region $R
  echo "Mașina rulează. IP nou: $(public_ip "$ID")  (containerele pornesc singure în ~1-2 minute)"
  echo "Dacă ți s-a schimbat și IP-ul tău: ./deploy/ec2.sh allow-my-ip"
  ;;
allow-my-ip)
  MYIP=$(curl -s https://checkip.amazonaws.com | tr -d '\n')
  SG=$(aws ec2 describe-security-groups --filters Name=group-name,Values=$NAME --region $R \
       --query 'SecurityGroups[0].GroupId' --output text)
  for PORT in 22 8500 5032; do
    TO=$PORT; [ "$PORT" = 5032 ] && TO=5034
    for OLD in $(aws ec2 describe-security-groups --group-ids "$SG" --region $R \
        --query "SecurityGroups[0].IpPermissions[?FromPort==\`$PORT\`].IpRanges[].CidrIp" --output text); do
      aws ec2 revoke-security-group-ingress --group-id "$SG" --region $R --protocol tcp --port $PORT-$TO --cidr "$OLD" >/dev/null
    done
    aws ec2 authorize-security-group-ingress --group-id "$SG" --region $R --protocol tcp --port $PORT-$TO --cidr "$MYIP/32" >/dev/null
    echo "port $PORT-$TO deschis doar pentru $MYIP"
  done
  ;;
down)
  ID=$(instance_id)
  if [ -n "$ID" ]; then aws ec2 terminate-instances --instance-ids $ID --region $R >/dev/null
    aws ec2 wait instance-terminated --instance-ids $ID --region $R; echo "mașină ștearsă"; fi
  aws ec2 delete-security-group --group-name $NAME --region $R 2>/dev/null && echo "security group șters" || true
  aws ec2 delete-key-pair --key-name $NAME --region $R >/dev/null 2>&1 && echo "cheie ștearsă" || true
  rm -f "$KEY"
  ;;
*) echo "Folosire: $0 up|start|stop|status|allow-my-ip|down"; exit 1 ;;
esac
