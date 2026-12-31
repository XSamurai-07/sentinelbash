#!/usr/bin/env bash
# One monitoring cycle: five workers at the same time, then the alert rules.
# main.sh --in-order runs the workers one after another, to compare the time.
set -u
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
cd /

# Only one cycle can run at a time.
exec 9> "$DATA_DIR/monitor.lock" || stop 'Cannot open the lock file'
flock -n 9 || { printf 'Already running\n' >&2; exit 0; }

server=$(number_setting server.conf server_id 1 999999) || exit 1
workers=(auth port network system service)
pids=()

run_worker() {
  local start result=0 child
  start=$(date +%H:%M:%S.%3N)
  timeout 20s "$ROOT/scripts/$1_monitor.sh" &
  child=$!
  trap 'kill "$child" 2> /dev/null; exit 143' TERM
  wait "$child" || result=$?
  printf '%-8s PID %-7s %s -> %s  %s\n' "$1" "$child" "$start" "$(date +%H:%M:%S.%3N)" \
    "$( (( result == 0 )) && echo ok || echo "FAILED ($result)")"
  return "$result"
}

# When this script is stopped, it also stops its own workers.
trap 'if (( ${#pids[@]} > 0 )); then kill "${pids[@]}" 2> /dev/null; wait; fi; exit 143' INT TERM

failed=0 values='' SECONDS=0
note() { # worker result
  local word=ok
  if (( $2 != 0 )); then word=failed failed=1; printf 'Worker failed: %s\n' "$1" >&2; fi
  values+="${values:+,}($server, UTC_TIMESTAMP(), 'worker-$1', '$word', '$word')"
}

if [[ ${1:-} == --in-order ]]; then
  for worker in "${workers[@]}"; do
    result=0; run_worker "$worker" 9>&- || result=$?
    note "$worker" "$result"
  done
else
  for worker in "${workers[@]}"; do
    run_worker "$worker" 9>&- &
    pids+=("$!")
  done
  for i in "${!pids[@]}"; do
    result=0; wait "${pids[i]}" || result=$?
    note "${workers[i]}" "$result"
  done
  pids=()
fi

# Save which workers succeeded, so the website can show old or missing data honestly.
mariadb sentinelbash -e "INSERT INTO service_status
  (server_id, sample_utc, unit_name, state, collector_status) VALUES $values" < /dev/null || failed=1

# The rules run after the workers, because they need the new data.
if ! timeout 90s "$ROOT/scripts/alert_manager.sh" 9>&-; then
  printf 'Some alerts were not saved. Is the receiver running?\n' >&2
  failed=1
fi
exit "$failed"
