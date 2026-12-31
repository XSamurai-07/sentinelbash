#!/usr/bin/env bash
source /opt/sentinelbash/scripts/live.sh
require_login
case ${QUERY_STRING:-} in
  '')                  show_page alerts 'Alerts' ;;
  status=open)         show_page open 'Alerts' ;;
  status=acknowledged) show_page review 'Alerts' ;;
  status=resolved)     show_page closed 'Alerts' ;;
  *)                   fail_page '400 Bad Request' 'Unknown status' ;;
esac
