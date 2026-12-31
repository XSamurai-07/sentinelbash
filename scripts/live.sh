#!/usr/bin/env bash
source /opt/sentinelbash/scripts/session.sh
source /opt/sentinelbash/scripts/ui.sh
path=''

# Every V3 link now points to a live page instead of a sample file.
url() {
  case $1 in
    index)     printf 'dashboard.cgi' ;;
    hour)      printf 'dashboard.cgi?range=1h' ;;
    alerts)    printf 'alerts.cgi' ;;
    open)      printf 'alerts.cgi?status=open' ;;
    review)    printf 'alerts.cgi?status=acknowledged' ;;
    closed)    printf 'alerts.cgi?status=resolved' ;;
    ssh)       printf 'incident.cgi?id=104' ;;
    port)      printf 'incident.cgi?id=103' ;;
    disk)      printf 'incident.cgi?id=102' ;;
    logins)    printf 'authentication.cgi' ;;
    failures)  printf 'authentication.cgi?view=failed' ;;
    network)   printf 'network.cgi' ;;
    listeners) printf 'network.cgi?view=off-policy' ;;
    replay?)   printf 'replay.cgi?step=%s' "${1#replay}" ;;
    *)         printf '%s.cgi' "$1" ;;
  esac
}

# The V3 button becomes a real POST form with a CSRF token.
live_form() {
  local next_action=acknowledge
  if (( $1 == 1 )); then next_action=resolve; fi
  printf '<form action="update_alert.cgi" method="post">'
  printf '<input type="hidden" name="id" value="%s">' "$2"
  printf '<input type="hidden" name="action" value="%s">' "$next_action"
  printf '<input type="hidden" name="csrf" value="%s">' "$CSRF_TOKEN"
}

logout_form() {
  printf '<form action="logout.cgi" method="post">'
  printf '<input type="hidden" name="csrf" value="%s">' "$CSRF_TOKEN"
  printf '<button type="submit">Log out</button></form>'
}

# Read the three alert states from MariaDB.
load_alerts() {
  local rows alert_id state n
  rows=$(mariadb -N -B sentinelbash -e "SELECT alert_id, status
    FROM security_alerts WHERE alert_id BETWEEN 102 AND 104") || return 1
  states=(0 0 2)
  while read -r alert_id state; do
    case $state in open) n=0 ;; acknowledged) n=1 ;; resolved) n=2 ;; *) continue ;; esac
    states[104-alert_id]=$n
  done <<< "$rows"
  a=${states[0]} b=${states[1]} pending=0 ack=0 resolved=0
  for n in "${states[@]}"; do
    case $n in
      0) pending=$((pending+1)) ;;
      1) ack=$((ack+1)) ;;
      2) resolved=$((resolved+1)) ;;
    esac
  done
}

# V3 history plus the real operator actions, newest first.
history() {
  local rows changed actor state alert_id label i
  rows=$(mariadb -N -B sentinelbash -e "SELECT changed_utc, actor, new_status, alert_id
    FROM audit_logs ORDER BY action_id DESC LIMIT 50")
  section 'Activity history' reports 'Daily report →'
  grid 'TIME · UTC' ACTOR ACTIVITY INCIDENT
  while IFS=$'\t' read -r changed actor state alert_id; do
    [[ -n $changed ]] || continue
    label=Acknowledged
    if [[ $state == resolved ]]; then label='Resolved after review'; fi
    row; mono "$changed"; next; dim "$actor"; next; f "$mint" 2 "$label"; next
    printf '<a href="incident.cgi?id=%s">#%s</a>' "$alert_id" "$alert_id"; finish
  done <<< "$rows"
  row; mono '12:18 UTC'; next; dim monitor; next; dim 'Disk recovered to 74%'
  next; link disk '#102'; finish
  for i in 0 1 2; do
    row; mono "${eventTimes[i]} UTC"; next; dim monitor; next
    f "$text" 2 "${eventNames[i]}"; next; link "${eventPages[i]}" "#$((104-i))"; finish
  done
  closegrid
}

fail_page() {
  printf 'Status: %s\r\nContent-Type: text/html; charset=UTF-8\r\n\r\n' "$1"
  printf '<!doctype html><title>SentinelBash</title><h1>%s</h1>\n' "$2"
  exit 0
}

show_page() {
  load_alerts || fail_page '503 Service Unavailable' 'The database is not available'
  printf 'Content-Type: text/html; charset=UTF-8\r\nCache-Control: no-store\r\n\r\n'
  frame "$1" "$2"
}
