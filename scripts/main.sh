#!/usr/bin/env bash
set -u
exec 9> /var/lib/sentinelbash/monitor.lock
flock -n 9 || { printf 'Already running\n' >&2; exit 0; }

workers=(auth port network system service)
pids=()
for worker in "${workers[@]}"; do
  timeout 20s "/opt/sentinelbash/scripts/${worker}_monitor.sh" 9>&- &
  pids+=("$!")
done

failed=0
for i in "${!pids[@]}"; do
  if ! wait "${pids[i]}"; then
    printf 'Worker failed: %s\n' "${workers[i]}" >&2
    failed=1
  fi
done
exit "$failed"