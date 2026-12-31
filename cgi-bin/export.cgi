#!/usr/bin/env bash
source /opt/sentinelbash/scripts/live.sh
require_login
cell() {
  local v=$1
  case $v in [=+@-]*) v="'$v" ;; esac
  printf '"%s"' "${v//\"/\"\"}"
}
rows=$(mariadb -N -B sentinelbash -e "SELECT alert_id, opened_utc, severity,
  rule_id, subject, status FROM security_alerts ORDER BY alert_id DESC") ||
  fail_page '503 Service Unavailable' 'The database is not available'
printf 'Content-Type: text/csv; charset=UTF-8\r\n'
printf 'Content-Disposition: attachment; filename="sentinelbash-alerts.csv"\r\n\r\n'
printf 'id,time_utc,severity,event,source,status\r\n'
while IFS=$'\t' read -r id time severity event source status; do
  [[ -n $id ]] || continue
  printf '%s,' "$id"; cell "$time"; printf ','; cell "$severity"; printf ','
  cell "$event"; printf ','; cell "$source"; printf ','; cell "$status"; printf '\r\n'
done <<< "$rows"
