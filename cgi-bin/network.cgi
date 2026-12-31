#!/usr/bin/env bash
source /opt/sentinelbash/scripts/live.sh
require_login
case ${QUERY_STRING:-} in
  '')              show_page network 'Network exposure' ;;
  view=off-policy) show_page listeners 'Network exposure' ;;
  *)               fail_page '400 Bad Request' 'Unknown view' ;;
esac
