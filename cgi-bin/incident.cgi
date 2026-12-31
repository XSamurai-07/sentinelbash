#!/usr/bin/env bash
source /opt/sentinelbash/scripts/live.sh
require_login
case ${QUERY_STRING:-} in
  id=104) show_page ssh '#104 · SSH login failures' ;;
  id=103) show_page port '#103 · TCP listener' ;;
  id=102) show_page disk '#102 · Disk usage' ;;
  *)      fail_page '404 Not Found' 'Unknown alert' ;;
esac
