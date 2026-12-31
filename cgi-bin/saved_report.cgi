#!/usr/bin/env bash
# Show one saved report. Only exact report names are accepted, so no other file can be opened.
source /opt/sentinelbash/scripts/live.sh
require_login
[[ ${QUERY_STRING:-} =~ ^name=((daily|weekly)-20[0-9]{2}-[01][0-9]-[0-3][0-9])$ ]] ||
  fail_page '400 Bad Request' 'Unknown report'
file=$REPORT_DIR/${BASH_REMATCH[1]}.html
[[ -f $file && -r $file ]] || fail_page '404 Not Found' 'This report does not exist'
printf 'Content-Type: text/html; charset=UTF-8\r\nCache-Control: no-store\r\n\r\n'
cat -- "$file"
