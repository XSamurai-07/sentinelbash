#!/usr/bin/env bash
SESSION_DIR=${SENTINEL_DATA:-/var/lib/sentinelbash}/sessions
USERS_FILE=/etc/sentinelbash/users

redirect() {
  printf 'Status: 303 See Other\r\nLocation: %s\r\n%b\r\n' "$1" "${2:-}"
  exit 0
}

require_login() {
  local id expires
  id=$(printf '%s' "${HTTP_COOKIE:-}" | tr -d ' ' | tr ';' '\n' |
    sed -n 's/^sid=\([0-9a-f]\{64\}\)$/\1/p' | head -n 1)
  SESSION_FILE=$SESSION_DIR/$id
  [[ -n $id && -f $SESSION_FILE ]] || redirect /login.html
  read -r LOGIN_USER CSRF_TOKEN expires < "$SESSION_FILE"
  if (( $(date +%s) >= expires )); then
    rm -f -- "$SESSION_FILE"
    redirect /login.html
  fi
}
