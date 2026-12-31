#!/usr/bin/env bash
source /opt/sentinelbash/scripts/live.sh
require_login
case ${QUERY_STRING:-} in
  '')       show_page index 'Security overview' ;;
  range=1h) show_page hour 'Security overview' ;;
  *)        fail_page '400 Bad Request' 'Unknown range' ;;
esac
