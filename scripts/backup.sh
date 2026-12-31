#!/usr/bin/env bash
# Save a compressed copy of the database. Only the administrator can read it.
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

# The 30-second readings grow quickly. After a good backup, remove readings older than 30 days.
# Logins, alerts and history are never removed.
for table in system_metrics listening_ports network_connections service_status; do
  mariadb sentinelbash -e "DELETE FROM $table WHERE sample_utc < UTC_TIMESTAMP() - INTERVAL 30 DAY"
done
