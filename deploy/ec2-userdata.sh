#!/bin/bash
# Rulează o singură dată la prima pornire a mașinii EC2 (cloud-init). Log: /var/log/pad-setup.log
exec > /var/log/pad-setup.log 2>&1
set -x
curl -fsSL https://get.docker.com | sh
git clone https://github.com/CroniiDragon/CloudSmartProxy.git /opt/app
cd /opt/app
export COMPOSE_PARALLEL_LIMIT=1
F="-f docker-compose.yml -f docker-compose.override.yml -f docker-compose.static.yml -f docker-compose.cloud.yml"
docker compose $F build
docker compose $F up -d
echo "PAD-SETUP-DONE"
