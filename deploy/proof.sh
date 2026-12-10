#!/usr/bin/env bash
# Arată dovezi că aplicația rulează în AWS: mașina, firewall-ul, containerele și răspunsul API-ului.
# Folosire (din Git Bash): ./deploy/proof.sh      (mașina trebuie să fie pornită)
set -uo pipefail
export MSYS_NO_PATHCONV=1
cd "$(dirname "$0")/.."

AWS="aws"; [ -x "/c/Program Files/Amazon/AWSCLIV2/aws.exe" ] && AWS="/c/Program Files/Amazon/AWSCLIV2/aws.exe"
R=eu-north-1
KEY=~/.ssh/pad-lab4.pem

IP=$("$AWS" ec2 describe-instances --region $R \
  --filters Name=tag:Name,Values=pad-lab4 Name=instance-state-name,Values=running \
  --query 'Reservations[0].Instances[0].PublicIpAddress' --output text 2>/dev/null)
if [ -z "$IP" ] || [ "$IP" = "None" ]; then
  echo "Mașina nu rulează. Pornește-o: ./deploy/ec2.sh start"; exit 1
fi

echo "=== 1. Mașina din AWS (EC2, regiunea $R = Stockholm) ==="
"$AWS" ec2 describe-instances --region $R \
  --filters Name=tag:Name,Values=pad-lab4 Name=instance-state-name,Values=running \
  --query 'Reservations[].Instances[].{ID:InstanceId,Tip:InstanceType,Stare:State.Name,IP:PublicIpAddress,Pornita:LaunchTime}' \
  --output table

echo; echo "=== 2. Firewall (security group pad-lab4): cine are acces la ce port ==="
"$AWS" ec2 describe-security-groups --region $R --group-names pad-lab4 \
  --query 'SecurityGroups[0].IpPermissions[].{De_la:FromPort,Pana_la:ToPort,Sursa:IpRanges[0].CidrIp}' --output table

echo; echo "=== 3. Cele 9 containere de pe mașină (docker ps) ==="
ssh -i "$KEY" -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new ubuntu@"$IP" \
  'sudo docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"' 2>&1 | cut -c1-110

echo; echo "=== 4. Versiunea de cod de pe mașină (trebuie să fie ultimul commit din GitHub) ==="
ssh -i "$KEY" -o ConnectTimeout=10 ubuntu@"$IP" 'sudo git -C /opt/app log -1 --format="%h  %s  (%cd)"' 2>&1
echo "Ultimul commit local: $(git log -1 --format='%h  %s')"

echo; echo "=== 5. Adresele microserviciilor ==="
echo "Proxy (public):  http://$IP:9000/api/book"
echo "BookAPI 1:       http://$IP:5032/api/book   (doar IP-ul meu)"
echo "BookAPI 2:       http://$IP:5033/api/book   (doar IP-ul meu)"
echo "BookAPI 3:       http://$IP:5034/api/book   (doar IP-ul meu)"
echo "Consul:          http://$IP:8500            (doar IP-ul meu)"

echo; echo "=== 6. Răspunsul API-ului prin proxy ==="
curl -s -m 10 -i "http://$IP:9000/api/book" | head -n 12 | cut -c1-120
echo; echo "Cărți în baza de date: $(curl -s -m 10 http://$IP:9000/api/book | grep -o '"id"' | wc -l)"
