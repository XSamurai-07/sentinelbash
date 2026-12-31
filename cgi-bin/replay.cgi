#!/usr/bin/env bash
source /opt/sentinelbash/scripts/live.sh
require_login
if [[ ${QUERY_STRING:-} =~ ^step=([1-5])$ ]]; then
  show_page "replay${BASH_REMATCH[1]}" 'Login replay'
else
  fail_page '400 Bad Request' 'Unknown step'
fi
