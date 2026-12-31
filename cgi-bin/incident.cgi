#!/usr/bin/env bash
source /opt/sentinelbash/scripts/live.sh
require_login
[[ ${QUERY_STRING:-} =~ ^id=([1-9][0-9]{0,8})$ ]] || fail_page '404 Not Found' 'Unknown alert'
load_one "${BASH_REMATCH[1]}"
print_page ssh "#${aId[1]} · ${aName[1]}"
