#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
python3 -m unittest -v test_update113.py
sudo python3 apply113.py --check
sudo python3 apply113.py
sudo docker exec -i altartory-ev-staging-db-1 psql -v ON_ERROR_STOP=1 -U altartory -d altartory_ev < files/migrations/066-mobile113.sql
cd /home/ubuntu/altartory-ev-v2
sudo docker compose -p altartory-ev-staging build api
sudo docker compose -p altartory-ev-staging up -d --no-deps api
ready=0
for attempt in $(seq 1 30); do
 if curl -fsS http://127.0.0.1:8081/health >/dev/null 2>&1; then ready=1;break;fi
 sleep 2
done
if [ "$ready" != 1 ];then sudo docker logs --tail=60 altartory-ev-staging-api-1;exit 1;fi
for path in /customer/mobile/queue /customer/mobile/vehicle-connectors /customer/wallet-topups;do
 code=$(curl -sS -o /dev/null -w '%{http_code}' "http://127.0.0.1:8081$path")
 echo "$path HTTP=$code (401 expected without login)"
 [ "$code" = 401 ] || exit 1
done
echo 'Update113 installed. Queue is advisory. No charger commands, wallet changes or OCPP restart.'
