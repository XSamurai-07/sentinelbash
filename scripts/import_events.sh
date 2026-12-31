#!/usr/bin/env bash
# Save login records in the database. Reading the same file again adds nothing.
# Each line: UTC time <tab> source address <tab> account <tab> PASS or FAIL
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

file=${1:-}
[[ $file == - || -f $file ]] || stop 'Usage: import_events.sh FILE   (or - to read from a pipe)'
server=$(number_setting server.conf server_id 1 999999)

sql='START TRANSACTION;' good=0 rejected=0
tab=$'\t'

# uniq -c counts identical lines, so two equal records in one file both count.
while read -r copies line; do
  IFS=$tab read -r stamp source account result extra <<< "$line"
  if ! valid_time "$stamp" || ! valid_ip "$source" ||
     [[ ! $account =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]{0,31}$ ]] ||
     [[ ! $result =~ ^(PASS|FAIL)$ ]] || [[ -n $extra ]]; then
    rejected=$((rejected + copies))
    continue
  fi
  for ((copy = 1; copy <= copies; copy++)); do
    key="file|$stamp|$source|$account|$result|$copy"
    sql+="
INSERT INTO authentication_logs (server_id, source_key, time_utc, peer_ip, account, result)
  SELECT $server, '$key', '$stamp', '$source', '$account', '$result' FROM DUAL
  WHERE NOT EXISTS (SELECT 1 FROM authentication_logs
    WHERE server_id = $server AND source_key = '$key');
SELECT ROW_COUNT();"
    good=$((good + 1))
  done
done < <(cat -- "$file" | sort | uniq -c)

saved=0
if (( good > 0 )); then
  answers=$(printf '%s\nCOMMIT;\n' "$sql" | mariadb -N -B sentinelbash) || stop 'The records were not saved'
  while read -r one; do saved=$((saved + one)); done <<< "$answers"
fi
printf 'new=%d already_saved=%d rejected=%d\n' "$saved" "$((good - saved))" "$rejected"
