#!/usr/bin/env bash
# Rule SSH-01: too many failed logins from one address in a short time.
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

printf 'alerts_sent=%d\n' "$sent"
exit "$problems"
