#!/usr/bin/env bash
source /opt/sentinelbash/scripts/session.sh
require_login
[[ ${REQUEST_METHOD:-} == POST ]] || redirect /cgi-bin/dashboard.cgi
IFS= read -r -n 69 body || true
[[ $body == "csrf=$CSRF_TOKEN" ]] || redirect /cgi-bin/dashboard.cgi
rm -f -- "$SESSION_FILE"
redirect /login.html 'Set-Cookie: sid=; Path=/; Max-Age=0; HttpOnly; SameSite=Strict\r\n'
