#!/bin/sh
# Restore script for AeroGuard Database (Node B) from backup volume.
# Usage: ./restore.sh [BACKUP_FILE_PATH]
# If no file is passed, it restores the latest snapshot.
set -e

BACKUP_DIR="/backups"

if [ -n "$1" ]; then
  FILE="$1"
else
  FILE=$(ls -t "$BACKUP_DIR"/aeroguard_db_*.sql.gz 2>/dev/null | head -n 1)
fi

if [ -z "$FILE" ] || [ ! -f "$FILE" ]; then
  echo "[ERROR] File backup tidak ditemukan di $BACKUP_DIR!"
  exit 1
fi
PASS="${PGPASSWORD:-${DB_PASS:-SecretAeroPass123}}"
echo "[$(date)] Memulihkan database Node B ($DB_HOST/$DB_NAME) dari $FILE..."
gunzip -c "$FILE" | PGPASSWORD="$PASS" psql -h "$DB_HOST" -U "$DB_USER" -d "$DB_NAME"
echo "[$(date)] Restorasi selesai! Seluruh tabel dan data telah dipulihkan."
