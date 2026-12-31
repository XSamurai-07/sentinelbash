#!/usr/bin/env bash
source /opt/sentinelbash/scripts/live.sh
require_login
[[ ${QUERY_STRING:-} =~ ^id=([1-9][0-9]{0,8})\&step=([1-5])$ ]] || fail_page '400 Bad Request' 'Unknown step'
id=${BASH_REMATCH[1]} step=${BASH_REMATCH[2]}
load_one "$id"
load_attempts "$id" || fail_page '503 Service Unavailable' 'The database is not available'
(( step <= steps )) || fail_page '404 Not Found' 'No attempts to replay'
print_page "replay$step" 'Login replay'
