#!/usr/bin/env bash
# The rules. Every alert goes through the socket to the receiver.
#   SSH-01  too many failed logins from one address in a short time
#   NET-01  a listening port that is not approved
#   SYS-01  the disk is almost full
#   RES-01  high CPU or memory use, several checks in a row
#   SVC-01  a service that was running has stopped
#
# SSH-01:
# While failures keep coming, they belong to the same alert. A new alert can open
# only after the address has been quiet for longer than the window.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

server=$(number_setting server.conf server_id 1 999999)
limit=$(number_setting thresholds.conf ssh_failures 2 1000)
window=$(number_setting thresholds.conf ssh_window_seconds 10 86400)

# One line per failure: address, seconds, event number, time, alert it already belongs to.
rows=$(mariadb -N -B sentinelbash -e "
  SELECT l.peer_ip, TIMESTAMPDIFF(SECOND, '1970-01-01', l.time_utc), l.event_id, l.time_utc,
    COALESCE((SELECT MIN(a.message_id) FROM alert_events e
      JOIN security_alerts a ON a.alert_id = e.alert_id
      WHERE e.event_id = l.event_id AND a.rule_id = 'SSH-01'), '-')
  FROM authentication_logs l
  WHERE l.server_id = $server AND l.result = 'FAIL'
  ORDER BY l.peer_ip, l.time_utc, l.event_id") || stop 'The database did not answer'

sent=0 problems=0 current='' active=0
times=() stamps=() owners=()

# Send the finished group if it is an alert with something new in it.
close_group() {
  (( active )) || return 0
  local count=${#times[@]} linked=0 owner=$alert_id one
  for one in "${owners[@]}"; do
    if [[ $one != - ]]; then linked=$((linked + 1)); owner=$one; fi
  done
  (( linked < count )) || return 0
  printf '%s: %d failures from %s\n' "$owner" "$count" "$current"
  local first=${stamps[0]} last=${stamps[count-1]}
  if "$ROOT/sockets/alert_sender.sh" \
    "V2;$owner;SSH-01;$server;${opened/ /T}Z;$current;$count;${first/ /T}Z;${last/ /T}Z"; then
    sent=$((sent + 1))
  else
    problems=1
  fi
}

while IFS=$'\t' read -r address seconds event stamp owner; do
  [[ -n $address ]] || continue
  if [[ $address != "$current" ]]; then
    close_group
    current=$address active=0 times=() stamps=() owners=()
  fi
  if (( active )); then
    # Quiet for longer than the window: finish this alert and start counting again.
    if (( seconds - times[${#times[@]}-1] > window )); then
      close_group
      active=0 times=() stamps=() owners=()
    fi
  else
    # Drop failures older than the window.
    while (( ${#times[@]} > 0 && seconds - ${times[0]:-0} > window )); do
      times=("${times[@]:1}") stamps=("${stamps[@]:1}") owners=("${owners[@]:1}")
    done
  fi
  times+=("$seconds") stamps+=("$stamp") owners+=("$owner")
  if (( ! active && ${#times[@]} >= limit )); then
    active=1 alert_id=evt$event opened=$stamp
  fi
done <<< "$rows"
close_group

# ---------------------------------------------------------------- the other rules

disk_warning=$(number_setting thresholds.conf disk_warning 1 99)
disk_critical=$(number_setting thresholds.conf disk_critical 1 100)
load_high=$(number_setting thresholds.conf load_high 1 99)
load_checks=$(number_setting thresholds.conf load_checks 2 20)

ask() { mariadb -N -B sentinelbash -e "$1" < /dev/null || stop 'The database did not answer'; }

# When did this problem start? Take the first bad check after the last good one.
# The answer stays the same while the problem continues, so the alert ID also stays the same.
problem_start() { # table which-rows bad-condition
  ask "SELECT MIN(sample_utc) FROM $1 WHERE server_id = $server AND $2 AND $3 AND sample_utc >
    COALESCE((SELECT MAX(sample_utc) FROM $1 WHERE server_id = $server AND $2 AND sample_utc NOT IN
      (SELECT sample_utc FROM $1 WHERE server_id = $server AND $2 AND $3)), '1970-01-01 00:00:00')"
}

# Send one alert, unless it exists already or an earlier one is still being reviewed.
send_state() { # prefix rule subject count start opened
  local id known
  valid_time "$5" && valid_time "$6" || return 0
  id=$1-${5//[^0-9]/}-$(printf '%s' "$3" | cksum | cut -d' ' -f1)
  known=$(ask "SELECT COUNT(*) FROM security_alerts WHERE message_id = '$id' OR
    (server_id = $server AND rule_id = '$2' AND subject = '$3'
     AND status <> 'resolved' AND policy_version <> 'demo')")
  if [[ $known != 0 ]]; then return 0; fi
  printf '%s: %s %s\n' "$id" "$2" "$3"
  if "$ROOT/sockets/alert_sender.sh" "V2;$id;$2;$server;${6/ /T}Z;$3;$4;${5/ /T}Z;${6/ /T}Z"; then
    sent=$((sent + 1))
  else
    problems=1
  fi
}

latest() { printf "(SELECT sample_utc FROM %s WHERE server_id = %s%s ORDER BY sample_utc DESC LIMIT 1)" "$1" "$server" "${2:-}"; }

# NET-01
rows=$(ask "SELECT address, port FROM listening_ports WHERE server_id = $server
  AND policy_match = 0 AND sample_utc = $(latest listening_ports)")
while read -r address port; do
  if [[ -z $address ]]; then continue; fi
  start=$(problem_start listening_ports '1=1' "address = '$address' AND port = $port AND policy_match = 0")
  send_state net NET-01 "$address:$port" 1 "$start" "$start"
done <<< "$rows"

# SYS-01 and RES-01
rows=$(ask "SELECT cpu_pct, ram_pct, disk_pct FROM system_metrics
  WHERE server_id = $server AND sample_utc = $(latest system_metrics)")
if [[ -n $rows ]]; then
  read -r cpu memory disk <<< "$rows"
  if (( disk > disk_warning )); then
    start=$(problem_start system_metrics '1=1' "disk_pct > $disk_warning")
    send_state sys SYS-01 /var 1 "$start" "$start"
  fi
  if (( disk > disk_critical )); then
    ask "UPDATE security_alerts SET severity = 'critical' WHERE server_id = $server AND rule_id = 'SYS-01'
      AND subject = '/var' AND status <> 'resolved' AND severity = 'medium' AND policy_version <> 'demo'"
  fi
  for subject in cpu memory; do
    if [[ $subject == cpu ]]; then value=$cpu column=cpu_pct; else value=$memory column=ram_pct; fi
    if (( value <= load_high )); then continue; fi
    start=$(problem_start system_metrics '1=1' "$column > $load_high")
    checks=$(ask "SELECT sample_utc FROM system_metrics WHERE server_id = $server
      AND sample_utc >= '$start' ORDER BY sample_utc LIMIT $load_checks")
    count=$(printf '%s\n' "$checks" | grep -c . || true)
    if (( count == load_checks )); then
      send_state res RES-01 "$subject" "$count" "$start" "$(printf '%s\n' "$checks" | tail -n 1)"
    fi
  done
fi

# SVC-01. A service that never ran is "not set up yet", not "stopped".
rows=$(ask "SELECT s.unit_name FROM service_status s WHERE s.server_id = $server
  AND s.state IN ('inactive', 'failed') AND s.unit_name NOT LIKE 'worker-%'
  AND s.sample_utc = $(latest service_status " AND unit_name NOT LIKE 'worker-%'")
  AND EXISTS (SELECT 1 FROM service_status r WHERE r.server_id = s.server_id
    AND r.unit_name = s.unit_name AND r.state = 'active')")
while read -r unit; do
  if [[ -z $unit ]]; then continue; fi
  start=$(problem_start service_status "unit_name = '$unit'" "state IN ('inactive', 'failed')")
  send_state svc SVC-01 "$unit" 1 "$start" "$start"
done <<< "$rows"

# Alerts that waited while the receiver was off get another try.
for item in "$DATA_DIR"/queue/*.msg; do
  if [[ -f $item ]]; then "$ROOT/sockets/alert_sender.sh" || problems=1; fi
  break
done

printf 'alerts_sent=%d\n' "$sent"
exit "$problems"
