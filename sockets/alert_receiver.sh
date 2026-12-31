#!/usr/bin/env bash
# Listen on 127.0.0.1:9090. Check every message, then save each good alert once.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../scripts/common.sh"

limit=$(number_setting thresholds.conf ssh_failures 2 1000)
policy=$(name_setting thresholds.conf ssh_policy)
max_length=256

reject() { printf 'REJECTED: %s\n' "$1" >&2; }

handle() {
  local version id rule server opened source count first last extra answer
  IFS=';' read -r version id rule server opened source count first last extra <<< "$1"

  [[ $version == V2 && -n $last && -z $extra ]] || { reject 'unknown version or wrong number of fields'; return; }
  [[ $id =~ ^(evt[0-9]{1,18}|demo-[0-9]{1,9})$ ]] || { reject 'bad alert ID'; return; }
  [[ $rule == SSH-01 ]]              || { reject 'unknown rule'; return; }
  [[ $server =~ ^[1-9][0-9]{0,5}$ ]] || { reject 'bad server number'; return; }
  valid_ip "$source"                 || { reject 'bad address'; return; }
  [[ $count =~ ^[1-9][0-9]{0,5}$ ]] && (( count >= limit )) || { reject 'bad count'; return; }

  # 2026-12-31T10:00:05Z becomes 2026-12-31 10:00:05
  local name value
  for name in opened first last; do
    value=${!name}
    [[ $value == *T*Z ]] || { reject 'bad time'; return; }
    value=${value%Z}; value=${value/T/ }
    valid_time "$value" || { reject 'bad time'; return; }
    printf -v "$name" '%s' "$value"
  done
  [[ ! $first > $opened && ! $opened > $last ]] || { reject 'times are in the wrong order'; return; }

  # The alert is saved only if the database really holds that many failures.
  answer=$(mariadb -N -B sentinelbash -e "
    START TRANSACTION;
    INSERT INTO security_alerts (server_id, message_id, rule_id, subject,
        opened_utc, severity, status, policy_version)
      SELECT $server, '$id', 'SSH-01', '$source', '$opened', 'high', 'open', '$policy' FROM DUAL
      WHERE NOT EXISTS (SELECT 1 FROM security_alerts WHERE message_id = '$id')
        AND (SELECT COUNT(*) FROM authentication_logs WHERE server_id = $server
          AND peer_ip = '$source' AND result = 'FAIL'
          AND time_utc BETWEEN '$first' AND '$last') >= $count;
    INSERT INTO alert_events (alert_id, event_id)
      SELECT a.alert_id, l.event_id FROM security_alerts a
      JOIN authentication_logs l ON l.server_id = a.server_id AND l.peer_ip = a.subject
      WHERE a.message_id = '$id' AND a.rule_id = 'SSH-01'
        AND a.server_id = $server AND a.subject = '$source'
        AND l.result = 'FAIL' AND l.time_utc BETWEEN '$first' AND '$last'
        AND NOT EXISTS (SELECT 1 FROM alert_events x
          WHERE x.alert_id = a.alert_id AND x.event_id = l.event_id);
    COMMIT;
    SELECT a.alert_id, COUNT(e.event_id) FROM security_alerts a
      JOIN alert_events e ON e.alert_id = a.alert_id
      WHERE a.message_id = '$id' AND a.subject = '$source' AND a.server_id = $server
      GROUP BY a.alert_id;" < /dev/null) || { reject "$id: the database did not save it"; return; }

  [[ -n $answer ]] || { reject "$id: no matching failures in the database"; return; }
  printf 'SAVED: %s is alert #%s with %s events\n' "$id" "${answer%%$'\t'*}" "${answer##*$'\t'}"
}

printf 'Listening on 127.0.0.1:9090\n'
too_long=0
# -d ignores the keyboard, -l listens, -k keeps listening, -w 5 is the limit for a silent connection.
# If one connection still blocks the others, their alerts wait in the sender queue and are tried again.
nc -d -l -k -w 5 127.0.0.1 9090 | while IFS= read -r -n "$((max_length + 1))" line; do
  if (( ${#line} > max_length )); then too_long=1; continue; fi
  if (( too_long )); then too_long=0; reject 'message is too long'; continue; fi
  if [[ -n $line ]]; then handle "$line"; fi
done || true
stop 'The listener stopped'
