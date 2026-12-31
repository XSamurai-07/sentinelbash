#!/usr/bin/env bash
# Prove that a backup works: load it into a separate test database and compare.
# The real database is only read, never changed.
set -euo pipefail
file=${1:?Usage: restore_test.sh BACKUP_FILE}
test_db=sentinelbash_test

gzip -t "$file"
mariadb -e "DROP DATABASE IF EXISTS $test_db; CREATE DATABASE $test_db"
gzip -dc "$file" | mariadb "$test_db"

different=0
for table in authentication_logs security_alerts alert_events audit_logs; do
  live=$(mariadb -N -e "SELECT COUNT(*) FROM sentinelbash.$table")
  copy=$(mariadb -N -e "SELECT COUNT(*) FROM $test_db.$table")
  word=same
  if [[ $live != "$copy" ]]; then word=DIFFERENT different=1; fi
  printf '%-20s live=%s restored=%s %s\n' "$table" "$live" "$copy" "$word"
done

printf '\nThe newest reviewed alert, read from the restored copy:\n'
mariadb -t "$test_db" -e "SELECT a.alert_id, a.rule_id, a.subject, l.actor, l.old_status, l.new_status, l.changed_utc
  FROM audit_logs l JOIN security_alerts a ON a.alert_id = l.alert_id
  WHERE a.alert_id = (SELECT alert_id FROM audit_logs ORDER BY action_id DESC LIMIT 1) ORDER BY l.action_id"
mariadb -e "DROP DATABASE $test_db"

if (( different )); then
  printf 'The numbers differ. If monitoring ran in between, make a new backup and test it at once.\n' >&2
  exit 1
fi
printf 'Restore test passed\n'
