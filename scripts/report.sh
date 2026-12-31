#!/usr/bin/env bash
# Save a daily or weekly report as an HTML page.
#   report.sh daily               yesterday
#   report.sh weekly              the last 7 full days
#   report.sh daily 2026-12-27    a day (or the 7 days that start on that day)
set -euo pipefail
umask 027
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

kind=${1:-}
case $kind in
  daily)  days=1 ;;
  weekly) days=7 ;;
  *) stop 'Usage: report.sh daily|weekly [START_DATE]' ;;
esac
start=${2:-$(date -u -d "$days days ago" +%F)}
valid_time "$start 00:00:00" || stop 'The date must look like 2026-12-27'
end=$(date -u -d "$start + $days days" +%F)
server=$(number_setting server.conf server_id 1 999999)
out=$DATA_DIR/reports/$kind-$start.html

# mariadb -H prints the answer as an HTML table and makes special characters safe.
query() {
  local answer
  answer=$(mariadb -H sentinelbash -e "$1" < /dev/null) || stop 'The database did not answer'
  if [[ -z $answer ]]; then printf '<p>Nothing in this period.</p>\n'
  else printf '%s\n' "${answer//<TABLE BORDER=1>/<table border=\"1\" cellpadding=\"8\" cellspacing=\"0\">}"; fi
}
period() { printf "%s >= '%s' AND %s < '%s'" "$1" "$start" "$1" "$end"; }

trap 'rm -f -- "$out.part"' EXIT
{
  printf '<!doctype html><html lang="en"><head><meta charset="utf-8"><title>SentinelBash %s report</title></head>\n' "$kind"
  printf '<body bgcolor="#EFF2F6" text="#293752" link="#2449BF"><font face="Segoe UI, Arial, sans-serif">\n'
  printf '<p><a href="/cgi-bin/reports.cgi">&larr; Back to reports</a></p>\n'
  printf '<h1>SentinelBash %s report</h1>\n<p>From %s 00:00 UTC to %s 00:00 UTC (not included)</p>\n' "$kind" "$start" "$end"

  printf '<h2>SSH logins</h2>\n'
  query "SELECT CASE result WHEN 'PASS' THEN 'Successful' ELSE 'Failed' END AS Result, COUNT(*) AS Total
    FROM authentication_logs WHERE server_id = $server AND $(period time_utc) GROUP BY result ORDER BY result"

  printf '<h2>Addresses with the most failed logins</h2>\n'
  query "SELECT peer_ip AS Address, COUNT(*) AS Failed, COUNT(DISTINCT account) AS Accounts
    FROM authentication_logs WHERE server_id = $server AND result = 'FAIL' AND $(period time_utc)
    GROUP BY peer_ip ORDER BY Failed DESC, Address LIMIT 10"

  printf '<h2>Alerts</h2>\n'
  query "SELECT alert_id AS Alert, opened_utc AS 'Time (UTC)', rule_id AS Rule, subject AS Subject,
    severity AS Severity, status AS 'Status now', IF(policy_version = 'demo', 'sample', 'live') AS Data
    FROM security_alerts WHERE server_id = $server AND $(period opened_utc) ORDER BY opened_utc, alert_id"

  printf '<h2>Operator actions</h2>\n'
  query "SELECT l.changed_utc AS 'Time (UTC)', l.actor AS Person, l.alert_id AS Alert,
    l.old_status AS 'From', l.new_status AS 'To' FROM audit_logs l
    JOIN security_alerts a ON a.alert_id = l.alert_id
    WHERE a.server_id = $server AND $(period l.changed_utc) ORDER BY l.changed_utc, l.action_id"

  printf '<h2>Server</h2>\n'
  query "SELECT COUNT(*) AS Checks, ROUND(AVG(cpu_pct)) AS 'CPU average %', MAX(cpu_pct) AS 'CPU highest %',
    MAX(ram_pct) AS 'Memory highest %', MAX(disk_pct) AS 'Disk highest %'
    FROM system_metrics WHERE server_id = $server AND $(period sample_utc) HAVING COUNT(*) > 0"

  printf '<p>Created %s UTC</p>\n</font></body></html>\n' "$(date -u '+%F %T')"
} > "$out.part"
mv -f -- "$out.part" "$out"
printf 'Report saved: %s\n' "$out"
