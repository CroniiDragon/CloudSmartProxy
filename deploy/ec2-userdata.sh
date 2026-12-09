#!/bin/bash
# Rulează o singură dată la prima pornire a mașinii EC2 (cloud-init). Log: /var/log/pad-setup.log
exec > /var/log/pad-setup.log 2>&1
set -x
curl -fsSL https://get.docker.com | sh
git clone https://github.com/CroniiDragon/CloudSmartProxy.git /opt/app
cd /opt/app
export COMPOSE_PARALLEL_LIMIT=1
F="-f docker-compose.yml -f docker-compose.override.yml -f docker-compose.cloud.yml"
docker compose $F build
docker compose $F up -d
# CD: la fiecare 2 minute verifică GitHub și face deploy dacă există un commit nou cu CI verde
echo '*/2 * * * * root /bin/bash /opt/app/deploy/auto-deploy.sh >> /var/log/pad-deploy.log 2>&1' > /etc/cron.d/pad-deploy
echo "PAD-SETUP-DONE"
