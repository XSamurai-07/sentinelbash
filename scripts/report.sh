#!/usr/bin/env bash
set -euo pipefail
umask 027
kind=${1:-}
case $kind in
  daily)  start=$(date -u -d yesterday +%F) ;;
  weekly) start=$(date -u -d '7 days ago' +%F) ;;
  *) printf 'Usage: report.sh daily|weekly\n' >&2; exit 2 ;;
esac
end=$(date -u +%F)
out=/var/lib/sentinelbash/reports/$kind-$start.html
query() { mariadb -H sentinelbash -e "$1"; }

{
  printf '<!doctype html><title>%s report</title>\n' "$kind"
  printf '<h1>%s report</h1><p>%s to %s, 00:00 UTC</p>\n' "$kind" "$start" "$end"
  printf '<h2>SSH logins</h2>\n'
  query "SELECT result, COUNT(*) AS total FROM authentication_logs
         WHERE time_utc >= '$start' AND time_utc < '$end' GROUP BY result"
  printf '<h2>Alerts</h2>\n'
  query "SELECT severity, status, COUNT(*) AS total FROM security_alerts
         WHERE opened_utc >= '$start' AND opened_utc < '$end'
         GROUP BY severity, status"
} > "$out.part"
mv "$out.part" "$out"
printf 'Report saved: %s\n' "$out"
