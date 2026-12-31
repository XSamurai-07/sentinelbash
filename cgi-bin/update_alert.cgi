#!/usr/bin/env bash
source /opt/sentinelbash/scripts/live.sh
require_login
[[ ${REQUEST_METHOD:-} == POST ]] || fail_page '405 Method Not Allowed' 'Use the form'
[[ ${CONTENT_LENGTH:-} =~ ^[1-9][0-9]{0,2}$ ]] || fail_page '400 Bad Request' 'Invalid form'
IFS= read -r -n "$CONTENT_LENGTH" body || true

form='^id=([1-9][0-9]{0,8})&action=(acknowledge|resolve)&csrf=([0-9a-f]{64})$'
[[ $body =~ $form ]] || fail_page '400 Bad Request' 'Invalid form'
alert_id=${BASH_REMATCH[1]} choice=${BASH_REMATCH[2]} token=${BASH_REMATCH[3]}
[[ $token == "$CSRF_TOKEN" ]] || fail_page '403 Forbidden' 'Open the page again and retry'

case $choice in
  acknowledge) old=open new=acknowledged ;;
  resolve)     old=acknowledged new=resolved ;;
esac
mariadb sentinelbash -e "
  START TRANSACTION;
  UPDATE security_alerts SET status = '$new'
    WHERE alert_id = $alert_id AND status = '$old';
  INSERT INTO audit_logs (alert_id, actor, changed_utc, old_status, new_status)
    SELECT $alert_id, '$LOGIN_USER', UTC_TIMESTAMP(), '$old', '$new'
    FROM DUAL WHERE ROW_COUNT() = 1;
  COMMIT;" || fail_page '503 Service Unavailable' 'The change was not saved'
redirect "/cgi-bin/incident.cgi?id=$alert_id"
