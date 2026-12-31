#!/usr/bin/env bash
source /opt/sentinelbash/scripts/live.sh
require_login
read_period || fail_page '400 Bad Request' 'Choose two real dates, the first one not after the second'
show_page reports "Reports"
