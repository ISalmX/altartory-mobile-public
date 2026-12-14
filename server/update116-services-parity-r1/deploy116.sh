#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
python3 -m unittest discover -s . -p test_update116.py -v
sudo python3 apply116.py --check
# Read-only prerequisite check before any file or schema changes.
sudo docker exec -i altartory-ev-staging-db-1 psql -v ON_ERROR_STOP=1 -U altartory -d altartory_ev <<'SQL'
DO $$ BEGIN IF to_regclass('ev2.mobile_requests113') IS NULL OR to_regclass('ev2.mobile_coupons113') IS NULL THEN RAISE EXCEPTION 'Install update113 first'; END IF; END $$;
SQL
UPDATE116_BACKUP="/home/ubuntu/altartory-ev-v2/backups/before-116-services-$(date -u +%Y%m%dT%H%M%S)-$$"
sudo mkdir -m 700 -- "$UPDATE116_BACKUP"
# Save database before the additive identifier migration; no financial rows are edited.
sudo docker exec altartory-ev-staging-db-1 pg_dump -Fc -U altartory -d altartory_ev | sudo tee "$UPDATE116_BACKUP/database.dump" > /dev/null
sudo chmod 600 "$UPDATE116_BACKUP/database.dump"
sudo python3 apply116.py --backup-dir "$UPDATE116_BACKUP"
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
for route in /staff/service-center116 /staff/coupon-history116;do
 code=$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:8081$route")
 [ "$code" = 401 ] || { echo "FAIL: $route HTTP=$code";exit 1; }
done
curl -fsS http://127.0.0.1:8081/assets116/update116.js > /dev/null
curl -fsS http://127.0.0.1:8081/ | python3 -c 'import sys;assert "/assets116/update116.js?v=116-r1" in sys.stdin.read();print("Frontend116 OK")'
echo "Update116 installed. Backup: $UPDATE116_BACKUP. No OCPP restart or charger commands. Refresh browser once."
