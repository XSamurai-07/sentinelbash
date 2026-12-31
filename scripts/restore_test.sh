#!/usr/bin/env bash
set -euo pipefail
file=${1:?Usage: restore_test.sh BACKUP_FILE}
test_db=sentinelbash_test

gzip -t "$file"
mariadb -e "DROP DATABASE IF EXISTS $test_db; CREATE DATABASE $test_db"
gzip -dc "$file" | mariadb "$test_db"

for table in authentication_logs security_alerts audit_logs; do
  live=$(mariadb -N -e "SELECT COUNT(*) FROM sentinelbash.$table")
  copy=$(mariadb -N -e "SELECT COUNT(*) FROM $test_db.$table")
  printf '%-20s live=%s restored=%s\n' "$table" "$live" "$copy"
done
