#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
MODE=${1:---check}
SITE=${SITE128:-/home/ubuntu/altartory-ev-v2}
CONTAINER=${CONTAINER128:-altartory-ev-staging-api-1}
if [[ "$MODE" != --check && "$MODE" != --install ]]; then echo 'Use --check or --install'; exit 2; fi
python3 apply128.py --site "$SITE" --check
# Refuse a stale host copy: validate the actual running frontend before writing.
for NAME in index.html update108.js update108.css; do
  HOST_SHA=$(sha256sum "$SITE/static/$NAME" | cut -d ' ' -f 1)
  LIVE_SHA=$(docker exec "$CONTAINER" sha256sum "/app/static/$NAME" | cut -d ' ' -f 1)
  if [[ "$HOST_SHA" != "$LIVE_SHA" ]]; then echo "STOP: running frontend differs from host ($NAME). Send the current static archive before installing."; exit 1; fi
done
if [[ "$MODE" == --check ]]; then echo 'PASS: running frontend matches host. No files changed.'; exit 0; fi
BACKUP=$(python3 apply128.py --site "$SITE" --install-files)
if [[ "$BACKUP" == ALREADY_INSTALLED ]]; then echo 'Update128 already installed'; exit 0; fi
rollback128() {
  echo 'Static copy failed. Restoring the previous index.'
  for NAME in update108.js update108.css index.html; do
    docker cp "$BACKUP/$NAME" "$CONTAINER:/app/static/.$NAME.restore128" && docker exec -u 0 "$CONTAINER" mv "/app/static/.$NAME.restore128" "/app/static/$NAME" || true
  done
  python3 apply128.py --site "$SITE" --rollback "$BACKUP" || true
}
trap rollback128 ERR
for NAME in update108.js update108.css; do
  docker cp "$SITE/static/$NAME" "$CONTAINER:/app/static/.$NAME.tmp"
  docker exec -u 0 "$CONTAINER" sh -c 'chmod 644 "$1" && mv "$1" "$2"' sh "/app/static/.$NAME.tmp" "/app/static/$NAME"
done
docker cp "$SITE/static/index.html" "$CONTAINER:/app/static/.index128.tmp.html"
docker exec -u 0 "$CONTAINER" sh -c 'chmod 644 /app/static/.index128.tmp.html && mv /app/static/.index128.tmp.html /app/static/index.html'
LIVE_SHA=$(docker exec "$CONTAINER" sha256sum /app/static/index.html | cut -d ' ' -f 1)
HOST_SHA=$(sha256sum "$SITE/static/index.html" | cut -d ' ' -f 1)
[[ "$HOST_SHA" == "$LIVE_SHA" ]]
trap - ERR
echo "Update128 static navigation installed. Backup: $BACKUP"
echo 'No API/OCPP restart, database migration, charger commands or balance changes. Refresh browser.'
