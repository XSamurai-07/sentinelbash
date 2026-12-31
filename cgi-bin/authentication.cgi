#!/usr/bin/env bash
source /opt/sentinelbash/scripts/live.sh
require_login
case ${QUERY_STRING:-} in
  '')          show_page logins 'Authentication' ;;
  view=failed) show_page failures 'Authentication' ;;
  *)           fail_page '400 Bad Request' 'Unknown view' ;;
esac
