#!/usr/bin/env bash
# Send alerts to the receiver. An alert stays in a private queue until the database has it.
# With no message, it only tries the queue again.
set -euo pipefail
umask 077
source "$(dirname "${BASH_SOURCE[0]}")/../scripts/common.sh"

queue=$DATA_DIR/queue
mkdir -p "$queue/failed"
exec 8> "$queue/lock"
flock -w 30 8 || stop 'Another sender is still working'

if (( $# > 0 )); then
  shape='^V2;(evt[0-9]{1,18}|demo-[0-9]{1,9}|(net|sys|res|svc)-[0-9]{14}-[0-9]{1,10});[]A-Za-z0-9:.;/_*@[-]{1,220}$'
  [[ $1 =~ $shape ]] || stop 'Bad message'
  printf '%s\n' "$1" > "$queue/${BASH_REMATCH[1]}.msg"
fi

# Ask the database, because "sent" does not prove "saved".
is_saved() { # id count
  local linked
  if [[ $1 =~ ^(net|sys|res|svc)- ]]; then
    linked=$(mariadb -N -B sentinelbash -e "SELECT COUNT(*) FROM security_alerts
      WHERE message_id = '$1'" < /dev/null) || return 1
    (( linked == 1 ))
    return
  fi
  linked=$(mariadb -N -B sentinelbash -e "SELECT COUNT(*) FROM alert_events e
    JOIN security_alerts a ON a.alert_id = e.alert_id
    WHERE a.message_id = '$1'" < /dev/null) || return 1
  (( linked >= $2 ))
}

waiting=0
for item in "$queue"/*.msg; do
  [[ -f $item ]] || continue
  id=$(basename "$item" .msg) saved=0
  IFS= read -r message < "$item"
  IFS=';' read -r _ _ _ _ _ _ count _ <<< "$message"
  [[ $count =~ ^[1-9][0-9]{0,5}$ ]] || { mv "$item" "$queue/failed/"; waiting=1; continue; }

  for attempt in 1 2 3; do
    if { printf '%s\n' "$message" > /dev/tcp/127.0.0.1/$PORT; } 2> /dev/null; then
      for check in 1 2 3 4 5; do
        if is_saved "$id" "$count"; then saved=1; break 2; fi
        sleep 0.5
      done
    else
      sleep 1
    fi
  done

  if (( saved )); then
    rm -f -- "${queue:?}/${id:?}.msg" "${queue:?}/${id:?}.tries"
    printf '%s: saved in the database\n' "$id"
    continue
  fi
  waiting=1 tries=0
  if [[ -f $queue/$id.tries ]]; then read -r tries < "$queue/$id.tries"; fi
  [[ $tries =~ ^[0-9]{1,3}$ ]] || tries=0
  tries=$((10#$tries + 1))
  if (( tries >= 10 )); then
    mv "$item" "$queue/failed/"
    rm -f -- "${queue:?}/${id:?}.tries"
    printf '%s: stopped after 10 rounds, moved to queue/failed\n' "$id" >&2
  else
    printf '%s\n' "$tries" > "$queue/$id.tries"
    printf '%s: not saved yet, kept in the queue\n' "$id" >&2
  fi
done
exit "$waiting"
