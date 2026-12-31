#!/usr/bin/env bash
set -eu
umask 077
source /opt/sentinelbash/scripts/session.sh

# Write why a login was refused to Apache's error log. Never write the password.
refuse() { printf 'SentinelBash login refused: %s\n' "$1" >&2; redirect /login.html; }

decode() { local v=${1//+/ }; printf '%b' "${v//%/\\x}"; }

[[ ${REQUEST_METHOD:-} == POST ]] || redirect /login.html
[[ ${CONTENT_LENGTH:-} =~ ^[1-9][0-9]{0,2}$ ]] || refuse 'form is empty or too long'
IFS= read -r -n "$CONTENT_LENGTH" body || true

user='' pass=''
IFS='&' read -r -a fields <<< "$body"
for field in "${fields[@]}"; do
  case $field in
    username=*) user=$(decode "${field#*=}") ;;
    password=*) pass=$(decode "${field#*=}") ;;
  esac
done

[[ $user =~ ^[a-z][a-z0-9]{0,31}$ ]] || refuse "username format, ${#user} characters"
if printf '%s' "$pass" | htpasswd -vi "$USERS_FILE" "$user" >/dev/null 2>&1; then
  id=$(openssl rand -hex 32)
  csrf=$(openssl rand -hex 32)
  printf '%s %s %s\n' "$user" "$csrf" "$(( $(date +%s) + 1800 ))" > "$SESSION_DIR/$id"
  redirect /cgi-bin/dashboard.cgi "Set-Cookie: sid=$id; Path=/; HttpOnly; SameSite=Strict\r\n"
fi
refuse "wrong username or password"
