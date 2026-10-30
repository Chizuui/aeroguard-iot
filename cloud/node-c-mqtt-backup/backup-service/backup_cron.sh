#!/bin/sh
# Daily logical backup of Node B (PostgreSQL). Keeps 7 days.
set -e

TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
BACKUP_DIR="/backups"
mkdir -p "$BACKUP_DIR"

echo "[$(date)] Menjalankan pencadangan database Node B ($DB_HOST/$DB_NAME)..."
pg_dump -h "$DB_HOST" -U "$DB_USER" "$DB_NAME" | gzip > "$BACKUP_DIR/aeroguard_db_$TIMESTAMP.sql.gz"
echo "[$(date)] Berhasil dicadangkan ke $BACKUP_DIR/aeroguard_db_$TIMESTAMP.sql.gz"

find "$BACKUP_DIR" -type f -name "*.sql.gz" -mtime +7 -exec rm {} \;
