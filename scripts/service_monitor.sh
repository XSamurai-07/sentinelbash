#!/usr/bin/env bash
# Save the state of every service in config/services.conf.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

server=$(number_setting server.conf server_id 1 999999)
list=$ROOT/config/services.conf
[[ -r $list ]] || stop 'services: the list is missing'

# Prints active, inactive, failed, not-installed...
unit_state() {
  local answer line loaded='' active=''
  answer=$(systemctl show -p LoadState -p ActiveState -- "$1") || return 1
  while IFS= read -r line; do
    case $line in LoadState=*) loaded=${line#*=} ;; ActiveState=*) active=${line#*=} ;; esac
  done <<< "$answer"
  if [[ $loaded == not-found ]]; then active=not-installed; fi
  if [[ $active == reloading ]]; then active=active; fi
  [[ $active =~ ^[a-z-]{1,16}$ ]] || return 1
  printf '%s' "$active"
}

values='' total=0 running=0
while IFS='|' read -r units name _; do
  if [[ $units == \#* || -z $name ]]; then continue; fi
  [[ $units =~ ^[A-Za-z0-9@._-]+(,[A-Za-z0-9@._-]+)?$ ]] || stop 'services: bad line in the list'
  first=${units%%,*}
  state=$(unit_state "$first") || stop "services: no answer about $first"
  if [[ $state != active && $units == *,* ]]; then
    if [[ $(unit_state "${units#*,}") == active ]]; then state=active; fi
  fi
  if [[ $state == active ]]; then running=$((running + 1)); fi
  values+="${values:+,}($server, UTC_TIMESTAMP(), '$first', '$state', 'ok')"
  total=$((total + 1))
done < "$list"
(( total > 0 )) || stop 'services: the list is empty'

mariadb sentinelbash -e "INSERT INTO service_status
  (server_id, sample_utc, unit_name, state, collector_status) VALUES $values" < /dev/null ||
  stop 'services: not saved'
printf 'services: running=%d of %d\n' "$running" "$total"
