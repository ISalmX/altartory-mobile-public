#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
sudo python3 apply115.py --check
sudo python3 apply115.py
sudo docker exec -i altartory-ev-staging-db-1 psql -v ON_ERROR_STOP=1 -U altartory -d altartory_ev < files/migrations/067-vehicle-identifiers115.sql
cd /home/ubuntu/altartory-ev-v2
sudo docker compose -p altartory-ev-staging build api
sudo docker compose -p altartory-ev-staging up -d --no-deps api
ready=0
for attempt in $(seq 1 30);do
 if curl -fsS http://127.0.0.1:8081/health >/dev/null 2>&1;then ready=1;break;fi
 sleep 2
done
[ "$ready" = 1 ] || { sudo docker logs --tail=60 altartory-ev-staging-api-1;exit 1; }
# Confirm that the real bundled renderer was refreshed.
curl -fsS http://127.0.0.1:8081/update11.js | python3 -c 'import sys;assert "تعديل رقم الشصي" in sys.stdin.read();print("Frontend115 OK")'
echo 'Update115 installed. Open vehicle registry and refresh once. No OCPP restart or charger commands.'
