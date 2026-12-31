#!/usr/bin/env bash
set -eu
umask 077
source /opt/sentinelbash/scripts/session.sh

decode() { local v=${1//+/ }; printf '%b' "${v//%/\\x}"; }

[[ ${REQUEST_METHOD:-} == POST ]] || redirect /login.html
[[ ${CONTENT_LENGTH:-} =~ ^[1-9][0-9]{0,2}$ ]] || redirect /login.html
IFS= read -r -n "$CONTENT_LENGTH" body || true

user='' pass=''
IFS='&' read -r -a fields <<< "$body"
for field in "${fields[@]}"; do
  case $field in
    username=*) user=$(decode "${field#*=}") ;;
    password=*) pass=$(decode "${field#*=}") ;;
  esac
done

[[ $user =~ ^[a-z][a-z0-9]{0,31}$ ]] || redirect /login.html
if printf '%s' "$pass" | htpasswd -vi "$USERS_FILE" "$user" >/dev/null 2>&1; then
  id=$(openssl rand -hex 32)
  csrf=$(openssl rand -hex 32)
  printf '%s %s %s\n' "$user" "$csrf" "$(( $(date +%s) + 1800 ))" > "$SESSION_DIR/$id"
  redirect /cgi-bin/dashboard.cgi "Set-Cookie: sid=$id; Path=/; HttpOnly; SameSite=Strict\r\n"
fi
redirect /login.html
