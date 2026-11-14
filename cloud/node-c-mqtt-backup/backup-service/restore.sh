#!/bin/sh
# Restore a gzipped MySQL dump into Node B.
set -e

FILE="${1:-}"
if [ -z "$FILE" ] || [ ! -f "$FILE" ]; then
  echo "Usage: restore.sh /backups/aeroguard_db_YYYYMMDD_HHMMSS.sql.gz"
  exit 1
fi

echo "[restore] Restoring $FILE into $DB_HOST/$DB_NAME..."
gunzip -c "$FILE" | mysql -h "$DB_HOST" -u "$DB_USER" -p"$DB_PASS" "$DB_NAME"
echo "[restore] Done."
