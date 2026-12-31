#!/usr/bin/env bash
# Save the TCP ports that are listening, and compare them with the approved list.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

server=$(number_setting server.conf server_id 1 999999)
allowed=$ROOT/config/allowed_ports.conf
[[ -r $allowed ]] || stop 'ports: the approved list is missing'

approved=$'\n'
while IFS='|' read -r address port _; do
  if [[ $address == \#* || -z $port ]]; then continue; fi
  approved+="$address|$port"$'\n'
done < "$allowed"

lines=$(ss -H -l -n -t) || stop 'ports: ss did not work'
values='' total=0 bad=0 seen=$'\n'
while read -r _ _ _ endpoint _; do
  port=${endpoint##*:} address=${endpoint%:*}
  # 127.0.0.53%lo becomes 127.0.0.53
  if [[ $address == *%* ]]; then
    close=''; if [[ $address == \[* ]]; then close=']'; fi
    address=${address%%\%*}$close
  fi
  [[ $address =~ ^(\*|[0-9.]+|\[[0-9a-f:.]+\])$ && $port =~ ^[0-9]{1,5}$ ]] || stop 'ports: unknown line from ss'
  if [[ $seen == *$'\n'"$address|$port"$'\n'* ]]; then continue; fi
  seen+="$address|$port"$'\n'
  match=1
  if [[ $approved != *$'\n'"$address|$port"$'\n'* ]]; then match=0 bad=$((bad + 1)); fi
  values+="${values:+,}($server, UTC_TIMESTAMP(), 'tcp', '$address', $port, $match)"
  total=$((total + 1))
done <<< "$lines"
(( total > 0 )) || stop 'ports: no listening port was found'

mariadb sentinelbash -e "INSERT INTO listening_ports
  (server_id, sample_utc, protocol, address, port, policy_match) VALUES $values" < /dev/null ||
  stop 'ports: not saved'
printf 'ports: listening=%d unapproved=%d\n' "$total" "$bad"
