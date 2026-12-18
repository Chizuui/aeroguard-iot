#!/bin/sh
# Daily logical backup of Node B (MySQL). Keeps 7 days.
set -e

TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
BACKUP_DIR="/backups"
mkdir -p "$BACKUP_DIR"

echo "[backup] Dumping $DB_NAME from $DB_HOST..."
mysqldump -h "$DB_HOST" -u "$DB_USER" -p"$DB_PASS" "$DB_NAME" | gzip > "$BACKUP_DIR/aeroguard_db_$TIMESTAMP.sql.gz"

# Prune backups older than 7 days
find "$BACKUP_DIR" -type f -name "aeroguard_db_*.sql.gz" -mtime +7 -delete

echo "[backup] Done: aeroguard_db_$TIMESTAMP.sql.gz"
