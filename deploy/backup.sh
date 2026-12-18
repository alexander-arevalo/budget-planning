#!/usr/bin/env bash
# Nightly Postgres backup to OCI Object Storage, using the VM's instance
# principal (no API keys stored on the VM). Run from cron, for example:
#   0 18 * * * /opt/budget-app/backup.sh >> /opt/budget-app/backup.log 2>&1
# 18:00 UTC is 2:00 AM in Manila. Settings can be overridden from the
# environment; the defaults match the setup plan.
set -euo pipefail

APP_DIR=${APP_DIR:-/opt/budget-app}
BUCKET=${BACKUP_BUCKET:-budget-backups}
OCI=${OCI_BIN:-oci}   # cron's PATH may not include it: set OCI_BIN to the full path

cd "$APP_DIR"

stamp=$(date -u +%Y-%m-%dT%H%M%SZ)
dump=$(mktemp "/tmp/budget-${stamp}.XXXXXX.dump")
trap 'rm -f "$dump"' EXIT

echo "$(date -u +%FT%TZ) backup: dumping database"
# pg_dump runs inside the db container, which already has the user and
# database names in its environment, so nothing is read from .env here.
docker compose exec -T db sh -c 'pg_dump -U "$POSTGRES_USER" -Fc "$POSTGRES_DB"' > "$dump"

# Check the archive is readable before uploading it.
docker compose exec -T db pg_restore --list < "$dump" > /dev/null
size=$(stat -c %s "$dump")
echo "$(date -u +%FT%TZ) backup: dump OK (${size} bytes), uploading to ${BUCKET}"

"$OCI" os object put --auth instance_principal \
  --bucket-name "$BUCKET" \
  --name "budget-${stamp}.dump" \
  --file "$dump" \
  --no-overwrite

echo "$(date -u +%FT%TZ) backup: done"
