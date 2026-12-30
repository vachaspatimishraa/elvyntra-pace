#!/usr/bin/env bash
set -euo pipefail

# Daily encrypted PostgreSQL backup -> Cloudflare R2 (30-day retention)
# Required env: DATABASE_URL, BACKUP_PASSPHRASE, R2_BUCKET, R2_ENDPOINT
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
OUT_FILE="/tmp/elvyntra_pace_${STAMP}.sql.gz.enc"

pg_dump "${DATABASE_URL}" --no-owner --no-acl \
  | gzip -9 \
  | openssl enc -aes-256-cbc -pbkdf2 -salt -pass env:BACKUP_PASSPHRASE -out "${OUT_FILE}"

aws s3 cp "${OUT_FILE}" "s3://${R2_BUCKET}/backups/$(basename "${OUT_FILE}")" \
  --endpoint-url "${R2_ENDPOINT}"

rm -f "${OUT_FILE}"
echo "Backup uploaded: elvyntra_pace_${STAMP}.sql.gz.enc"
