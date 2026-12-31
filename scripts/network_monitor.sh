#!/usr/bin/env bash
# Save the TCP connections that are open now.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

server=$(number_setting server.conf server_id 1 999999)
lines=$(ss -H -n -t state established) || stop 'network: ss did not work'

clean() { # [::ffff:192.168.64.8]:80 becomes 192.168.64.8:80, and fe80::1%enp0s1 becomes fe80::1
  local value=$1 address port close=''
  port=${value##*:} address=${value%:*}
  if [[ $address == \[* ]]; then close=']'; fi
  if [[ $address == *%* ]]; then address=${address%%\%*}$close; fi
  if [[ $address =~ ^\[::ffff:([0-9.]+)\]$ ]]; then address=${BASH_REMATCH[1]}; fi
  printf '%s:%s' "$address" "$port"
}

good='^([0-9.]+|\[[0-9a-f:.]+\]):[0-9]{1,5}$'
values='' total=0
while read -r _ _ local_end peer_end _; do
  if [[ -z $local_end ]]; then continue; fi
  local_end=$(clean "$local_end") peer_end=$(clean "$peer_end")
  [[ $local_end =~ $good && $peer_end =~ $good ]] || stop 'network: unknown line from ss'
  values+="${values:+,}($server, UTC_TIMESTAMP(), '$local_end', '$peer_end', 'ESTABLISHED')"
  total=$((total + 1))
  if (( total == 500 )); then break; fi
done <<< "$lines"
# "No connections" is also a result, so it gets its own row.
if (( total == 0 )); then values="($server, UTC_TIMESTAMP(), '-', '-', 'NONE')"; fi

mariadb sentinelbash -e "INSERT INTO network_connections
  (server_id, sample_utc, local_endpoint, peer_endpoint, state) VALUES $values" < /dev/null ||
  stop 'network: not saved'
printf 'network: connections=%d\n' "$total"
