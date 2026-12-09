#!/bin/bash
# Test de reziliență pe cloud: oprește bookapi2, scrie prin proxy, repornește, verifică replay-ul.
#   ./deploy/resilience-test.sh        (necesită mașina EC2 și cheia SSH create de ec2.sh up)
cd "$(dirname "$0")/.."
IP=$(./deploy/ec2.sh status | sed -n 's/.*IP public: *//p'); [ -z "$IP" ] && { echo "Nu există mașină EC2."; exit 1; }
S="ssh -i $HOME/.ssh/pad-lab4.pem -o ConnectTimeout=10 ubuntu@$IP"
ID=$(cat /proc/sys/kernel/random/uuid 2>/dev/null || python -c "import uuid;print(uuid.uuid4())")
code() { curl -s -m 4 "http://$IP:$1/api/book/$ID" -o /dev/null -w "%{http_code}"; }

echo "[1] opresc bookapi2";       $S "sudo docker stop app-bookapi2-1" >/dev/null; sleep 5
echo "[2] PUT prin proxy:";       curl -s -m 10 -X PUT "http://$IP:9000/api/book" -H "Content-Type: application/json" \
                                    -d "{\"id\":\"$ID\",\"title\":\"Reziliență\",\"author\":\"T\"}" -o /dev/null -w "    HTTP %{http_code}\n"
echo "[3] cartea: bookapi1=$(code 5032) bookapi2=$(code 5033) bookapi3=$(code 5034)  (200=există, 000=oprit)"
echo "[4] GET x6, servit de:";    for i in 1 2 3 4 5 6; do curl -s -o /dev/null -D - "http://$IP:9000/api/book?r=$i" | grep -i x-served | tr -d '\r'; done | sort | uniq -c
echo "[5] repornesc bookapi2";    $S "sudo docker start app-bookapi2-1" >/dev/null
for i in $(seq 1 15); do sleep 4; c=$(code 5033); echo "    t+$((i*4))s bookapi2: $c"; [ "$c" = 200 ] && break; done
curl -s -X DELETE "http://$IP:9000/api/book/$ID" -o /dev/null -w "[6] curățenie DELETE %{http_code}\n"
