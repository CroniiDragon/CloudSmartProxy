#!/bin/bash
# CD "pull": rulează pe mașina EC2 din cron la fiecare 2 minute (vezi /etc/cron.d/pad-deploy).
# Dacă există un commit nou pe main ȘI CI-ul lui (GitHub Actions) a trecut -> reconstruiește și repornește aplicația.
# Corpul e într-o funcție ca scriptul să poată fi înlocuit de `git reset` în timp ce rulează.
REPO=CroniiDragon/CloudSmartProxy
APP=/opt/app
COMPOSE="-f docker-compose.yml -f docker-compose.override.yml -f docker-compose.cloud.yml"
log() { echo "$(date -u +%FT%TZ) [auto-deploy] $*"; }

main() {
  exec 9>/var/lock/pad-deploy.lock; flock -n 9 || return 0   # nu rula de două ori în paralel
  cd "$APP" || return 1
  git fetch -q origin main || { log "git fetch a eșuat"; return 0; }

  NEW=$(git rev-parse origin/main); CUR=$(git rev-parse HEAD)
  [ "$NEW" = "$CUR" ] && return 0

  # Starea CI pentru commit-ul nou: "status conclusion" sau "none"
  RESULT=$(curl -s -m 15 "https://api.github.com/repos/$REPO/actions/runs?head_sha=$NEW&per_page=1" | python3 -c '
import sys, json
try:
    runs = json.load(sys.stdin).get("workflow_runs", [])
    print(runs[0]["status"], runs[0]["conclusion"] or "-") if runs else print("none -")
except Exception:
    print("error -")')
  set -- $RESULT; STATUS=$1; CONCL=$2

  if [ "$STATUS" != "completed" ]; then
    log "commit ${NEW:0:7}: CI încă nu s-a terminat ($STATUS), aștept"; return 0
  fi
  if [ "$CONCL" != "success" ]; then
    log "commit ${NEW:0:7}: CI = $CONCL, NU fac deploy"; return 0
  fi

  log "commit ${NEW:0:7}: CI a trecut, fac deploy (era ${CUR:0:7})"
  git reset -q --hard "$NEW"
  export COMPOSE_PARALLEL_LIMIT=1
  docker compose $COMPOSE build -q && docker compose $COMPOSE up -d && docker image prune -f >/dev/null \
    && log "deploy terminat: ${NEW:0:7}" || log "deploy EȘUAT pentru ${NEW:0:7}"
}

main
exit 0
