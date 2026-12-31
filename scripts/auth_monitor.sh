#!/usr/bin/env bash
# Read new SSH logins from the Ubuntu journal and save them in the database.
# The cursor is a bookmark: the next run continues after the last line that was read.
set -euo pipefail
umask 077
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

server=$(number_setting server.conf server_id 1 999999)
state=$DATA_DIR/state
mkdir -p "$state"

# Without this group, the journal looks empty. An empty answer must not mean "no failed logins".
groups=" $(id -nG) "
[[ $groups == *' systemd-journal '* || $groups == *' adm '* || $groups == *' root '* ]] ||
  stop 'auth: this account cannot read the journal (run it as sentinel)'

read_journal() { journalctl -q -u ssh.service -o export --no-pager "$@"; }

cursor=''
if [[ -f $state/auth.cursor ]]; then IFS= read -r cursor < "$state/auth.cursor" || true; fi
work=$(mktemp "$state/auth.XXXXXX")
trap 'rm -f -- "$work"' EXIT

if [[ $cursor =~ ^[a-z0-9=\;]{10,180}$ ]]; then
  # If the bookmark is too old, read the last day again. Nothing is saved twice.
  read_journal --after-cursor="$cursor" > "$work" || read_journal --since=-24h > "$work" ||
    stop 'auth: the journal could not be read'
else
  read_journal --since=-24h > "$work" || stop 'auth: the journal could not be read'
fi

sql='START TRANSACTION;' found=0 last=$cursor key='' seconds='' message=''
failed='^Failed (password|keyboard-interactive/pam) for (invalid user )?(.*) from ([^ ]+) port [0-9]+( ssh2)?$'
passed='^Accepted [a-z/-]+ for ([^ ]+) from ([^ ]+) port [0-9]+( ssh2.*)?$'

# One journal record is finished: keep it if it is a login.
save_record() {
  local account source result
  if [[ $message =~ $failed ]]; then
    account=${BASH_REMATCH[3]} source=${BASH_REMATCH[4]} result=FAIL
  elif [[ $message =~ $passed ]]; then
    account=${BASH_REMATCH[1]} source=${BASH_REMATCH[2]} result=PASS
  else return 0; fi
  source=${source%%\%*}
  valid_ip "$source" && [[ $key =~ ^[a-z0-9=\;]{10,180}$ && $seconds =~ ^[0-9]{9,11}$ ]] || return 0
  # An attacker chooses the account name, so only simple characters are kept.
  account=${account//[^A-Za-z0-9_.-]/_}; account=${account:0:64}
  sql+="
INSERT INTO authentication_logs (server_id, source_key, time_utc, peer_ip, account, result)
  SELECT $server, 'journal|$key', '1970-01-01 00:00:00' + INTERVAL $seconds SECOND,
    '$source', '${account:-unknown}', '$result' FROM DUAL
  WHERE NOT EXISTS (SELECT 1 FROM authentication_logs
    WHERE server_id = $server AND source_key = 'journal|$key');
SELECT ROW_COUNT();"
  found=$((found + 1))
}

while IFS= read -r line; do
  case $line in
    '')                     save_record; key='' seconds='' message='' ;;
    __CURSOR=*)             key=${line#*=} last=$key ;;
    __REALTIME_TIMESTAMP=*) seconds=${line#*=}; seconds=${seconds%??????} ;;
    MESSAGE=*)              message=${line#*=} ;;
  esac
done < "$work"
save_record

saved=0
if (( found > 0 )); then
  answers=$(printf '%s\nCOMMIT;\n' "$sql" | mariadb -N -B sentinelbash) || stop 'auth: the logins were not saved'
  while read -r one; do saved=$((saved + one)); done <<< "$answers"
fi

# Move the bookmark only after the database has the logins.
if [[ -n $last ]]; then
  printf '%s\n' "$last" > "$work"
  mv -f -- "$work" "$state/auth.cursor"
fi
printf 'auth: found=%d new=%d\n' "$found" "$saved"
