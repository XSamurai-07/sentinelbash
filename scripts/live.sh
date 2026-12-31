#!/usr/bin/env bash
# Connects the V3 interface to the database. Functions here replace the V3 versions
# with the same name, so the original design in ui.sh stays unchanged.
source /opt/sentinelbash/scripts/session.sh
source /opt/sentinelbash/scripts/ui.sh
shopt -u patsub_replacement 2>/dev/null || true
path=''

query() { mariadb -N -B sentinelbash -e "$1" < /dev/null; }

# Make text from the database safe to show inside HTML.
esc() {
  local v=$1 amp='&amp;' lt='&lt;' gt='&gt;' quot='&quot;' apos='&#39;'
  v=${v//&/$amp}; v=${v//</$lt}; v=${v//>/$gt}; v=${v//\"/$quot}; v=${v//\'/$apos}
  printf '%s' "$v"
}

# 2026-12-31 10:04:15 becomes 31 Dec 10:04 (or 31 Dec 10:04:15 with "full")
short_time() {
  local months=(- Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec) length=5
  [[ $1 =~ ^[0-9]{4}-([0-9]{2})-([0-9]{2})\ ([0-9:]{8})$ ]] || { printf 'unknown'; return 0; }
  if [[ ${2:-} == full ]]; then length=8; fi
  printf '%s %s %s' "${BASH_REMATCH[2]}" "${months[10#${BASH_REMATCH[1]}]}" "${BASH_REMATCH[3]:0:length}"
}

# 258 becomes 4m 18s
duration() {
  if (( $1 >= 3600 )); then printf '%dh %dm' "$(($1/3600))" "$(($1%3600/60))"
  elif (( $1 >= 60 )); then printf '%dm %ds' "$(($1/60))" "$(($1%60))"
  else printf '%ds' "$1"; fi
}

# Every V3 link now points to a live page instead of a sample file.
url() {
  case $1 in
    index)     printf 'dashboard.cgi' ;;
    hour)      printf 'dashboard.cgi?range=1h' ;;
    alerts)    printf 'alerts.cgi' ;;
    open)      printf 'alerts.cgi?status=open' ;;
    review)    printf 'alerts.cgi?status=acknowledged' ;;
    closed)    printf 'alerts.cgi?status=resolved' ;;
    port)      printf 'incident.cgi?id=103' ;;
    disk)      printf 'incident.cgi?id=102' ;;
    id:*)      printf 'incident.cgi?id=%s' "${1#id:}" ;;
    replay:*)  local rest=${1#replay:}
               printf 'replay.cgi?id=%s&amp;step=%s' "${rest%%:*}" "${rest##*:}" ;;
    logins)    printf 'authentication.cgi' ;;
    failures)  printf 'authentication.cgi?view=failed' ;;
    network)   printf 'network.cgi' ;;
    listeners) printf 'network.cgi?view=off-policy' ;;
    *)         printf '%s.cgi' "$1" ;;
  esac
}

# The V3 button becomes a real POST form with a CSRF token.
live_form() {
  local next_action=acknowledge
  if (( $1 == 1 )); then next_action=resolve; fi
  printf '<form action="update_alert.cgi" method="post">'
  printf '<input type="hidden" name="id" value="%s">' "$2"
  printf '<input type="hidden" name="action" value="%s">' "$next_action"
  printf '<input type="hidden" name="csrf" value="%s">' "$CSRF_TOKEN"
}

logout_form() {
  printf '<form action="logout.cgi" method="post">'
  printf '<input type="hidden" name="csrf" value="%s">' "$CSRF_TOKEN"
  printf '<button type="submit">Log out</button></form>'
}

# ---------------------------------------------------------------- alerts

# SQL that reads alerts. $1 marks the rows, $2 chooses and sorts them.
alert_sql() {
  local where=$2 order=$3
  printf "SELECT '%s', a.alert_id, a.rule_id, a.subject, a.opened_utc, a.severity, a.status,
    COUNT(l.event_id), COALESCE(TIMESTAMPDIFF(SECOND, MIN(l.time_utc), MAX(l.time_utc)), 0),
    COALESCE(MIN(l.account), '-'), COUNT(DISTINCT l.account)
    FROM security_alerts a
    LEFT JOIN alert_events e ON e.alert_id = a.alert_id
    LEFT JOIN authentication_logs l ON l.event_id = e.event_id
    WHERE %s GROUP BY a.alert_id ORDER BY %s;" "$1" "$where" "$order"
}

# Read the counters, the chosen alerts and the most urgent unresolved alert.
# Position 0 is the urgent alert. The list starts at position 1.
load_alerts() {
  local where=${1:-1=1} rows kind id rule subject opened severity state events span account accounts i
  rows=$(query "SELECT 'S', status, COUNT(*) FROM security_alerts GROUP BY status;
    $(alert_sql P "a.status <> 'resolved'" "CASE a.status WHEN 'open' THEN 0 ELSE 1 END,
      CASE a.severity WHEN 'critical' THEN 0 WHEN 'high' THEN 1 WHEN 'medium' THEN 2 ELSE 3 END,
      a.opened_utc DESC, a.alert_id DESC LIMIT 1")
    $(alert_sql A "$where" 'a.opened_utc DESC, a.alert_id DESC LIMIT 100')") || return 1
  pending=0 ack=0 resolved=0 shown=0 urgent=0
  while IFS=$'\t' read -r kind id rule subject opened severity state events span account accounts; do
    case $kind in
      S) case $id in open) pending=$rule ;; acknowledged) ack=$rule ;; resolved) resolved=$rule ;; esac
         continue ;;
      P) i=0 urgent=1 ;;
      A) shown=$((shown+1)); i=$shown ;;
      *) continue ;;
    esac
    aId[i]=$id aRule[i]=$rule aSubject[i]=$(esc "$subject") aOpened[i]=$opened aLevel[i]=$severity
    aEvents[i]=$events aSpan[i]=$span aAccount[i]=$(esc "$account") aAccounts[i]=$accounts
    case $state in open) aState[i]=0 ;; acknowledged) aState[i]=1 ;; *) aState[i]=2 ;; esac
    case $rule in
      SSH-01) aName[i]='Repeated SSH login failures' ;;
      NET-01) aName[i]='Unapproved TCP listener' ;;
      SYS-01) aName[i]='Disk usage above 85%' ;;
      *)      aName[i]="Alert from rule $(esc "$rule")" ;;
    esac
  done <<< "$rows"
  total=$((pending + ack + resolved))
}

badge() {
  case ${aLevel[$1]} in
    critical) tag Critical "$red" "$wine" ;;
    high)     tag High "$red" "$wine" ;;
    medium)   tag Medium "$gold" "$amber" ;;
    *)        tag Low "$cyan" E5EEFF ;;
  esac
}

status() { local val=${aState[$1]}; f "${stateColor[val]}" 2 "● &nbsp;${stateLabel[val]}"; }

# The most urgent alert on the overview.
spotlight() {
  local accent=$coral color=$red word='PRIORITY REVIEW'
  if (( ! urgent )); then accent=078863
  elif [[ ${aLevel[0]} != high && ${aLevel[0]} != critical ]]; then accent=E59531 color=$gold; fi
  table "$panel"; td 6 "$accent"; next; card 20
  if (( ! urgent )); then
    mono 'QUEUE CLEAR' "$mint"; gap 10; b 'All alerts reviewed' "$ink" 5
    gap 8; f "$text" 3 'No alert is waiting. Closing an alert does not change the server itself.'
    gap 18; action reports 'Review report →'
  else
    if (( aState[0] == 1 )); then word='IN PROGRESS' color=$cyan; fi
    table "$panel"; echo '<td>'; mono "$word &nbsp; / &nbsp; #${aId[0]}" "$color"
    echo '</td><td align="right">'; mono "$(short_time "${aOpened[0]}") UTC"; end
    gap 8
    if [[ ${aRule[0]} == SSH-01 ]]; then
      b "${aEvents[0]} failed SSH logins in $(duration "${aSpan[0]}")" "$ink" 5
      gap 6; f "$text" 3 'Source '; mono "${aSubject[0]}" "$ink"; f "$text" 3 ' &nbsp;·&nbsp; '
      if (( aAccounts[0] > 1 )); then f "$text" 3 "${aAccounts[0]} accounts"
      else f "$text" 3 'Account '; b "${aAccount[0]}" "$ink" 3; fi
    else
      b "${aName[0]}" "$ink" 5; gap 6; f "$text" 3 'Subject '; mono "${aSubject[0]}" "$ink"
    fi
    gap 18; table "$panel"; echo '<td>'; action "id:${aId[0]}" "Investigate #${aId[0]} &nbsp; →"
    echo '</td><td align="right">'
    if [[ ${aRule[0]} == SSH-01 ]]; then link "replay:${aId[0]}:1" 'Replay the attempts ▷'
    else link alerts 'All alerts →'; fi
    end
  fi
  end; end
}

# The three newest alerts on the overview.
inbox() {
  local i
  for ((i = 1; i <= shown && i <= 3; i++)); do
    rule
    table "$panel" 11
    td 78; badge "$i"; next
    link "id:${aId[i]}" "<b>${aName[i]}</b>" "$ink" '' 3; gap 3; mono "#${aId[i]} &nbsp; · &nbsp; ${aSubject[i]}"
    echo '</td><td align="right" nowrap>'; status "$i"; gap 3; mono "$(short_time "${aOpened[i]}") UTC"; end
  done
  if (( shown == 0 )); then rule; card; f "$mint" 3 '✓ &nbsp; No alerts yet.'; end; fi
}

queue() {
  local i
  grid SEVERITY INCIDENT SOURCE UTC STATUS
  for ((i = 1; i <= shown; i++)); do
    if (( i % 2 )); then row; else row F6F8FB; fi
    badge "$i"; next; link "id:${aId[i]}" "${aName[i]}" "$ink" '' 3; gap 3; mono "#${aId[i]}"
    next; mono "${aSubject[i]}" "$text"; next; mono "$(short_time "${aOpened[i]}")"; next; status "$i"; finish
  done
  if (( shown == 0 )); then
    echo '<tr><td colspan="5">'; f "$mint" 3 '✓ &nbsp; No alerts in this view.'; echo ' &nbsp; '
    link alerts 'See all alerts'; finish
  fi
  closegrid
  if (( shown == 100 )); then card; dim 'Showing the newest 100 alerts.'; end; fi
}

list() {
  card; tab alerts "All · $total"; tab open "Open · $pending"; tab review "Acknowledged · $ack"; tab closed "Resolved · $resolved"; end
  queue; gap; link history 'Activity history →'
}

# ---------------------------------------------------------------- logins

# Print login rows. $1 is the rest of the SQL after SELECT columns.
login_table() {
  local rows stamp account source result
  rows=$(query "SELECT l.time_utc, l.account, l.peer_ip, l.result FROM authentication_logs l $1") || rows=''
  grid 'TIME · UTC' ACCOUNT 'SOURCE IP' RESULT
  while IFS=$'\t' read -r stamp account source result; do
    if [[ -z $stamp ]]; then continue; fi
    row; mono "$(short_time "$stamp" full)"; next; b "$(esc "$account")" "$text" 2; next; mono "$(esc "$source")" "$ink"; next
    if [[ $result == PASS ]]; then f "$mint" 2 Success; else f "$red" 2 Failed; fi
    finish
  done <<< "$rows"
  if [[ -z $rows ]]; then echo '<tr><td colspan="4">'; dim 'No login records.'; finish; fi
  closegrid
}

logins() {
  card; tab logins 'Latest attempts'; tab failures 'Failed only'; end
  if [[ $page == failures ]]; then
    section 'Latest 50 failed attempts' alerts 'View alerts →'
    login_table "WHERE l.result = 'FAIL' ORDER BY l.time_utc DESC, l.event_id DESC LIMIT 50"
  else
    section 'Latest 20 attempts' alerts 'View alerts →'
    login_table 'ORDER BY l.time_utc DESC, l.event_id DESC LIMIT 20'
  fi
  gap; link index '← View six-hour chart'
}

# Logins for each 15 minutes. The chart ends at the newest login record.
chart() {
  local bars=24 rows kind slot good bad i newest='' last=0 sumGood=0 sumBad=0 top=1 size time clock stride=8
  local pass=() fail=()
  if [[ $page == hour ]]; then bars=4 stride=1; fi
  rows=$(query "SELECT 'N', MAX(time_utc), FLOOR(MAX(TIMESTAMPDIFF(SECOND, '1970-01-01', time_utc)) / 900)
      FROM authentication_logs HAVING MAX(time_utc) IS NOT NULL;
    SELECT 'C', FLOOR(TIMESTAMPDIFF(SECOND, '1970-01-01', time_utc) / 900) AS slot,
      SUM(CASE WHEN result = 'PASS' THEN 1 ELSE 0 END), SUM(CASE WHEN result = 'FAIL' THEN 1 ELSE 0 END)
      FROM authentication_logs
      WHERE time_utc > (SELECT MAX(time_utc) FROM authentication_logs) - INTERVAL 7 HOUR
      GROUP BY slot") || rows=''
  for ((i = 0; i < bars; i++)); do pass[i]=0 fail[i]=0; done
  while IFS=$'\t' read -r kind slot good bad; do
    if [[ $kind == N ]]; then newest=$slot last=$good; continue; fi
    if [[ $kind != C ]]; then continue; fi
    i=$((slot - last + bars - 1))
    if (( i < 0 || i >= bars )); then continue; fi
    pass[i]=$good fail[i]=$bad
    sumGood=$((sumGood + good)) sumBad=$((sumBad + bad))
    if (( good + bad > top )); then top=$((good + bad)); fi
  done <<< "$rows"
  size=$((96 * 100 / top)); if (( size > 1600 )); then size=1600; fi

  table "$panel"; echo '<td>'; b 'SSH logins' "$ink" 4
  echo '</td><td align="right">'
  if [[ $page == hour ]]; then b '1 h' "$mint" 2; echo ' &nbsp; '; link index '6 h'
  else link hour '1 h'; echo ' &nbsp; '; b '6 h' "$mint" 2; fi
  end; gap 14
  f "$cyan" 2 "■ &nbsp;$sumGood successful"; echo ' &nbsp; &nbsp; '; f "$red" 2 "■ &nbsp;$sumBad failed"
  gap 5; if [[ -n $newest ]]; then dim "Up to the last record · $(short_time "$newest") UTC"; else dim 'No login records yet'; fi
  gap 12
  printf '<table width="100%%" role="img" aria-label="SSH logins per 15 minutes: %s successful, %s failed." cellpadding="0" cellspacing="0"><tr valign="bottom">' "$sumGood" "$sumBad"
  for ((i = 0; i < bars; i++)); do
    clock=$(( ((last - bars + 1 + i) % 96 + 96) % 96 ))
    printf -v time '%02d:%02d' "$((clock/4))" "$((clock%4*15))"
    printf '<td align="center" width="%s%%" height="96" title="%s UTC · %s successful, %s failed">' "$((100/bars))" "$time" "${pass[i]}" "${fail[i]}"
    echo '<table role="presentation" width="65%" cellpadding="0" cellspacing="0">'
    if (( fail[i] )); then echo "<tr><td height='$(( (fail[i]*size + 99) / 100 ))' bgcolor='#$red'></td></tr>"; fi
    if (( pass[i] )); then echo "<tr><td height='$(( (pass[i]*size + 99) / 100 ))' bgcolor='#4664D7'></td></tr>"; fi
    echo '</table></td>'
  done
  echo '</tr></table>'; rule; gap 6
  table "$panel"
  for ((i = 0; i < bars; i += stride)); do
    clock=$(( ((last - bars + 1 + i) % 96 + 96) % 96 ))
    printf -v time '%02d:%02d' "$((clock/4))" "$((clock%4*15))"
    echo '<td>'; mono "$time"; echo '</td>'
  done
  echo '</tr></table>'
  gap 14; link failures 'All failed logins →'
}

# ---------------------------------------------------------------- one alert

# The CGI page loads one alert first, so it is at position 1.
ssh() { incident; }

incident() {
  local i=1 id=${aId[1]} rule=${aRule[1]} cur=${aState[1]} what why finding prompt j color passed
  case $rule in
    SSH-01)
      what="${aEvents[1]} SSH login attempts from this address failed in $(duration "${aSpan[1]}")."
      why='Rule SSH-01 counts failed logins by source address. Five failures within five minutes open an alert. This alone does not prove a compromise.'
      passed=$(query "SELECT COUNT(*) FROM authentication_logs p
        JOIN security_alerts a ON a.server_id = p.server_id AND a.subject = p.peer_ip
        WHERE a.alert_id = $id AND p.result = 'PASS' AND p.time_utc >=
          (SELECT MIN(l.time_utc) FROM alert_events e
           JOIN authentication_logs l ON l.event_id = e.event_id WHERE e.alert_id = $id)") || passed='unknown'
      finding="Successful logins from this address since the first failure: $(esc "$passed")." ;;
    NET-01)
      what='A service is listening on a port that is not on the approved list.'
      why='Policy NET-01 compares listening ports with the approved list. A listening port alone cannot establish external reachability.'
      finding='Check which service uses the port. The port stays flagged until its configuration or the policy changes.' ;;
    SYS-01)
      what='Disk usage went above the warning threshold.'
      why='Rule SYS-01 opens an alert above 85% usage.'
      finding='Check that disk usage is below the 85% threshold again.' ;;
    *)
      what='A monitoring rule opened this alert.' why="Rule $(esc "$rule")." finding='Review the evidence.' ;;
  esac

  link alerts '← All alerts'; gap 12
  split
  table "$panel" 14; td 83; badge "$i"; next; status "$i"; echo '</td><td align="right">'
  mono "$(short_time "${aOpened[1]}") UTC &nbsp; · &nbsp; #$id"; end
  rule; card; f "$ink" 3 "$what"; gap 9; mono "SOURCE &nbsp; ${aSubject[1]}"; end
  rule
  case $rule in
    SSH-01)
      section 'SSH evidence' "replay:$id:1" 'Replay attempts ▷'
      login_table "JOIN alert_events e ON e.event_id = l.event_id WHERE e.alert_id = $id
        ORDER BY l.time_utc DESC, l.event_id DESC LIMIT 50" ;;
    NET-01) section 'Listener evidence' network 'Compare ports →'; card; mono "${aSubject[1]}" "$ink"; end ;;
    *)      section 'Evidence' system 'Host resources →'; card; mono "${aSubject[1]}" "$ink"; end ;;
  esac
  card; echo '<details><summary>'; b 'Why this alert fired' "$cyan" 2; echo '</summary>'; gap 8
  dim "$why"; echo '</details>'; end

  other; card 18; b 'Investigation' "$ink" 4; gap 12
  table "$panel"
  for j in 0 1 2; do
    if (( j > 0 )); then space 4 "$panel"; fi
    color=$line; if (( j <= cur )); then color=$brand; fi
    printf '<td width="33%%" height="6" bgcolor="#%s">' "$color"
  done
  end; gap 13; mono "STEP $((cur+1)) / 3" "$cyan"; gap 8
  if (( cur == 2 )); then
    b '✓ &nbsp; Resolved' "$mint"; gap 10; f "$text" 3 "$finding"; gap 16; link history 'View activity history →'
  else
    if (( cur == 0 )); then
      prompt="Acknowledge #$id"
      b 'Review the evidence'; gap 8; f "$text" 3 'Acknowledge this incident to take ownership. It stays in the queue until you resolve it.'
    else
      prompt='Resolve as reviewed'
      b 'Review the finding'; gap 8; f "$text" 3 "$finding"
    fi
    gap 18
    live_form "$cur" "$id"
    if (( cur == 1 )); then
      echo '<label><input type="checkbox" required>'; f "$text" 2 'I reviewed the finding'; echo '</label>'; gap 12
    fi
    printf '<button type="submit">%s</button></form>' "$prompt"
  fi
  gap 19; rule; gap 14; link index 'Back to overview'; end; end
}

# The logins that opened an SSH alert, one at a time.
load_attempts() {
  local rows stamp
  attempts=() steps=0
  rows=$(query "SELECT l.time_utc FROM alert_events e
    JOIN authentication_logs l ON l.event_id = e.event_id
    JOIN security_alerts a ON a.alert_id = e.alert_id
    WHERE e.alert_id = $1 AND l.time_utc <= a.opened_utc
    ORDER BY l.time_utc DESC, l.event_id DESC LIMIT 5") || return 1
  while read -r stamp; do
    if [[ -z $stamp ]]; then continue; fi
    attempts=("$stamp" ${attempts[@]+"${attempts[@]}"}); steps=$((steps+1))
  done <<< "$rows"
}

replay() {
  local current=${page#replay} id=${aId[1]} j fill inkColor stamp
  link "id:$id" "← Back to alert #$id"; gap 14
  split; card 20; mono 'HISTORICAL REPLAY &nbsp; / &nbsp; SSH'; gap 12
  b "One source, $steps attempts" "$ink" 5; gap 8
  f "$text" 3 "${aSubject[1]} &nbsp; · &nbsp; $(short_time "${attempts[0]}" | cut -c1-6)"
  gap 25
  table "$panel"
  for ((j = 1; j <= steps; j++)); do
    if (( j > 1 )); then space 5 "$panel"; fi
    if (( j == current )); then fill=$red inkColor=FFFFFF
    elif (( j < current )); then fill=$wine inkColor=$red
    else fill=$bg inkColor=$muted; fi
    td '19%' "$fill" center
    gap 14
    if (( j == current )); then b "$j" "$inkColor" 4; else link "replay:$id:$j" "$j" "$inkColor" '' 4; fi
    stamp=${attempts[j-1]}
    gap 6; mono "${stamp:11:8}" "$inkColor"; gap 14
  done
  end; gap 20
  table "$panel"; echo '<td>'
  if (( current > 1 )); then link "replay:$id:$((current-1))" '← Previous attempt'; else dim 'First attempt'; fi
  echo '</td><td align="right">'
  if (( current < steps )); then action "replay:$id:$((current+1))" 'Next attempt →'
  else action "id:$id" "Inspect alert #$id →"; fi
  end; end
  other; card 20; mono 'RULE &nbsp; / &nbsp; SSH-01' "$cyan"; gap 10
  b "$current of $steps failures" "$ink" 5; gap 10
  f "$text" 3 'Trigger when a single source records five failures within five minutes.'
  gap 20; rule; gap 14
  if (( current == steps )); then b 'Alert triggered' "$red"; gap 6; dim "$(short_time "${aOpened[1]}" full) UTC"
  else b 'Below threshold' "$mint"; gap 6; dim "Failures remaining before the alert: $((steps-current))."; fi
  end; end
  gap; card; dim 'Replay shows the original login events. Your current investigation status stays unchanged.'; end
}

# ---------------------------------------------------------------- history and report

# New alerts and operator actions, newest first.
history() {
  local rows stamp actor what id order
  rows=$(query "SELECT changed_utc, actor, new_status, alert_id, action_id FROM audit_logs
    UNION ALL SELECT opened_utc, 'monitor', rule_id, alert_id, 0 FROM security_alerts
    ORDER BY 1 DESC, 5 DESC, 4 DESC LIMIT 50") || rows=''
  section 'Activity history' reports 'Report →'
  grid 'TIME · UTC' ACTOR ACTIVITY INCIDENT
  while IFS=$'\t' read -r stamp actor what id order; do
    if [[ -z $stamp ]]; then continue; fi
    row; mono "$(short_time "$stamp" full)"; next; dim "$(esc "$actor")"; next
    case $what in
      acknowledged) f "$mint" 2 Acknowledged ;;
      resolved)     f "$mint" 2 'Resolved after review' ;;
      *)            f "$text" 2 "Alert opened by rule $(esc "$what")" ;;
    esac
    next; link "id:$id" "#$id"; finish
  done <<< "$rows"
  if [[ -z $rows ]]; then echo '<tr><td colspan="4">'; dim 'No activity yet.'; finish; fi
  closegrid
}

reports() {
  local rows good=0 bad=0
  rows=$(query "SELECT COALESCE(SUM(CASE WHEN result = 'PASS' THEN 1 ELSE 0 END), 0),
    COALESCE(SUM(CASE WHEN result = 'FAIL' THEN 1 ELSE 0 END), 0) FROM authentication_logs") || rows='unknown unknown'
  read -r good bad <<< "$rows"
  table "$green" 18; echo '<td>'; b 'Security report'; gap 6
  dim "All saved records · $total incidents"
  echo '</td><td align="right">'
  printf '<a download="sentinelbash-alerts.csv" href="export.cgi">'; b '↓ Download CSV' "$mint"; echo '</a>'; end
  gap; grid CATEGORY SUMMARY
  row; dim 'Incident status'; next; f "$ink" 3 "$pending open · $ack acknowledged · $resolved resolved"; finish
  row; dim 'SSH authentication'; next; f "$ink" 3 "$good successful logins · $bad failed attempts"; finish
  row; dim 'Network policy'; next; dim 'Sample: 1 of 4 TCP listeners outside policy'; finish
  row; dim 'Host services'; next; dim 'Sample: 4 running · 0 stopped'; finish; closegrid
  gap; section 'Export preview'; queue
}

# ---------------------------------------------------------------- pages

fail_page() {
  printf 'Status: %s\r\nContent-Type: text/html; charset=UTF-8\r\n\r\n' "$1"
  printf '<!doctype html><title>SentinelBash</title><h1>%s</h1>\n' "$2"
  exit 0
}

show_page() {
  local where='1=1'
  case $1 in
    open)   where="a.status = 'open'" ;;
    review) where="a.status = 'acknowledged'" ;;
    closed) where="a.status = 'resolved'" ;;
  esac
  load_alerts "$where" || fail_page '503 Service Unavailable' 'The database is not available'
  print_page "$1" "$2"
}

print_page() {
  printf 'Content-Type: text/html; charset=UTF-8\r\nCache-Control: no-store\r\n\r\n'
  frame "$1" "$2"
}

# Load one alert by number, or show "Unknown alert".
load_one() {
  load_alerts "a.alert_id = $1" || fail_page '503 Service Unavailable' 'The database is not available'
  (( shown == 1 )) || fail_page '404 Not Found' 'Unknown alert'
}
