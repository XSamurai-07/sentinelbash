#!/usr/bin/env bash
set -euo pipefail
umask 077
dir=/var/backups/sentinelbash
file=$dir/sentinelbash-$(date -u +%Y%m%dT%H%M%SZ).sql.gz

mkdir -p "$dir"
mariadb-dump --single-transaction sentinelbash | gzip > "$file.part"
gzip -t "$file.part"
mv "$file.part" "$file"
find "$dir" -name 'sentinelbash-*.sql.gz' -mtime +7 -delete
printf 'Backup saved: %s\n' "$file"
