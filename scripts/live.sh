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

# ---------------------------------------------------------------- the monitored server

CONFIG=/opt/sentinelbash/config
SERVER=$(sed -n 's/^server_id=\([1-9][0-9]\{0,5\}\)$/\1/p' "$CONFIG/server.conf" | head -n 1)
SERVER=${SERVER:-1}
CURRENT=300   # A check older than 5 minutes is shown as old.

# Read the latest checks once for each page.
load_host() {
  local rows kind a b c d e f
  host=unknown address=unknown
  mTime='' mAge='' cpu='' ram='' disk='' uptime=''
  pTime='' pAge='' ports=0 offPolicy=0 vTime='' vAge='' authAge='' nTime='' nAge=''
  units=$'\n' workerRows='' portAddress=() portNumber=() portMatch=() portAlert=()
  rows=$(query "SELECT 'H', hostname, private_ip FROM servers WHERE server_id = $SERVER;
    SELECT 'M', sample_utc, TIMESTAMPDIFF(SECOND, sample_utc, UTC_TIMESTAMP()), cpu_pct, ram_pct, disk_pct, uptime_s
      FROM system_metrics WHERE server_id = $SERVER ORDER BY sample_utc DESC LIMIT 1;
    SELECT 'P', p.sample_utc, TIMESTAMPDIFF(SECOND, p.sample_utc, UTC_TIMESTAMP()), p.address, p.port, p.policy_match,
      COALESCE((SELECT MAX(a.alert_id) FROM security_alerts a WHERE a.server_id = p.server_id AND a.rule_id = 'NET-01'
        AND a.policy_version <> 'demo' AND a.subject = CONCAT(p.address, ':', p.port)), 0)
      FROM listening_ports p WHERE p.server_id = $SERVER AND p.sample_utc =
        (SELECT sample_utc FROM listening_ports WHERE server_id = $SERVER ORDER BY sample_utc DESC LIMIT 1)
      ORDER BY p.policy_match, p.port, p.address;
    SELECT 'V', sample_utc, TIMESTAMPDIFF(SECOND, sample_utc, UTC_TIMESTAMP()), unit_name, state
      FROM service_status WHERE server_id = $SERVER AND unit_name NOT LIKE 'worker-%' AND sample_utc =
        (SELECT sample_utc FROM service_status WHERE server_id = $SERVER AND unit_name NOT LIKE 'worker-%' ORDER BY sample_utc DESC LIMIT 1);
    SELECT 'N', sample_utc, TIMESTAMPDIFF(SECOND, sample_utc, UTC_TIMESTAMP())
      FROM network_connections WHERE server_id = $SERVER ORDER BY sample_utc DESC LIMIT 1;
    SELECT 'W', w.unit_name, w.state, w.sample_utc, TIMESTAMPDIFF(SECOND, w.sample_utc, UTC_TIMESTAMP()),
      COALESCE((SELECT MAX(k.sample_utc) FROM service_status k WHERE k.server_id = w.server_id
        AND k.unit_name = w.unit_name AND k.state = 'ok'), '-')
      FROM service_status w WHERE w.server_id = $SERVER AND w.unit_name LIKE 'worker-%' AND w.sample_utc =
        (SELECT sample_utc FROM service_status WHERE server_id = $SERVER AND unit_name LIKE 'worker-%' ORDER BY sample_utc DESC LIMIT 1)
      ORDER BY w.unit_name") || return 1
  while IFS=$'\t' read -r kind a b c d e f; do
    case $kind in
      H) host=$(esc "$a") address=$(esc "$b") ;;
      M) mTime=$a mAge=$b cpu=$c ram=$d disk=$e uptime=$f ;;
      P) pTime=$a pAge=$b
         portAddress[ports]=$(esc "$c") portNumber[ports]=$d portMatch[ports]=$e portAlert[ports]=$f
         ports=$((ports+1)); if (( ! e )); then offPolicy=$((offPolicy+1)); fi ;;
      V) vTime=$a vAge=$b units+="$c=$d"$'\n' ;;
      N) nTime=$a nAge=$b ;;
      W) workerRows+="$a"$'\t'"$b"$'\t'"$c"$'\t'"$e"$'\n'
         if [[ $a == worker-auth && $b == ok ]]; then authAge=$d; fi ;;
    esac
  done <<< "$rows"
  load_services
}

# Join the service names in config/services.conf with their latest state.
load_services() {
  local unit name role rest
  services=0 servicesUp=0 serviceName=() serviceRole=() serviceState=()
  while IFS='|' read -r unit name role; do
    if [[ $unit == \#* || -z $name ]]; then continue; fi
    unit=${unit%%,*} rest=''
    if [[ $units == *$'\n'"$unit="* ]]; then rest=${units#*$'\n'"$unit="}; rest=${rest%%$'\n'*}; fi
    serviceName[services]=$(esc "$name") serviceRole[services]=$(esc "$role") serviceState[services]=$rest
    if [[ $rest == active ]]; then servicesUp=$((servicesUp+1)); fi
    services=$((services+1))
  done < "$CONFIG/services.conf"
}

is_current() { [[ -n $1 ]] && (( $1 <= CURRENT )); }

# "Checked 31 Dec 14:05 UTC", with a warning when it is old.
checked() { # time age
  if [[ -z $1 ]]; then f "$gold" 2 'No data yet'
  elif is_current "$2"; then dim "Checked $(short_time "$1" full) UTC"
  else f "$gold" 2 "Old data · last check $(short_time "$1") UTC"; fi
}

port_name() { # address port
  local a p name
  while IFS='|' read -r a p name; do
    if [[ $a != \#* && $p == "$2" && ( $a == "$1" || -z $1 ) ]]; then esc "$name"; return 0; fi
  done < "$CONFIG/allowed_ports.conf"
}

navbar() {
  echo '<header><nav aria-label="Workspace">'
  table "$night"; echo '<td align="center" height="66">'
  table "$night" 0 '94%'; td 39 "$night"; shield
  echo '</td><td width="23%" nowrap>'; b Sentinel FFFFFF 5; b Bash A4B9FF 5; echo '&nbsp; &nbsp;</td>'
  menu index Overview; menu alerts Alerts; menu logins Logins; menu network Network
  menu system System; menu history History; menu reports Reports
  echo '<td width="16%" align="right" nowrap>'
  if [[ -z $mTime ]]; then mono '● NO DATA' FAC279
  elif is_current "$mAge"; then mono '● ONLINE' 74E5C3
  else mono '● OLD DATA' FAC279; fi
  gap 2; f DCE6FF 2 "$host"
  end; end; echo '</nav></header>'
}

frame() {
  local page=$1 label=$2
  active=$page
  case $page in
    hour) active=index ;;
    open|review|closed|ssh|replay*) active=alerts ;;
    failures) active=logins ;;
    listeners) active=network ;;
  esac
  echo "<!doctype html><html lang='en'><head><meta charset='utf-8'><title>$label | SentinelBash</title><meta name='viewport' content='width=device-width,initial-scale=1'></head>"
  echo "<body bgcolor='#$bg' text='#$text' link='#$cyan' vlink='#$cyan' leftmargin='0' topmargin='0' marginwidth='0' marginheight='0'>"
  navbar
  echo '<table role="presentation" width="94%" align="center" cellspacing="0" cellpadding="0"><tr><td><main>'
  gap 18
  table "$bg"; echo '<td><div role="heading" aria-level="1">'; b "$label" "$ink" 6; echo '</div>'
  echo '</td><td align="right">'; mono "$(LC_ALL=C date -u '+%d %b %Y / %H:%M UTC' | tr a-z A-Z | sed 's# / # \&nbsp; / \&nbsp; #')"
  end; gap 16
  case $page in replay*) replay ;; *) "$page" ;; esac
  gap 16; rule; gap 10
  echo '<footer>'; table "$bg"; echo '<td>'; dim "SentinelBash &nbsp; / &nbsp; $host &nbsp; · &nbsp; $address"
  echo '</td><td align="right">'; logout_form; end; echo '</footer>'; gap
  echo '</main></td></tr></table></body></html>'
}

# The dark card on the overview.
host() {
  local n percent shade label word
  word="$servicesUp / $services services up →"
  table "$night" 18; echo '<td>'
  table "$night"; echo '<td>'; b 'Host health' FFFFFF 4
  echo '</td><td align="right">'
  if [[ -z $mTime || -z $vTime ]]; then link system 'No data yet →' FAC279
  elif ! is_current "$mAge" || ! is_current "$vAge"; then link system "Old data · $(short_time "$mTime") →" FAC279
  elif (( servicesUp < services )); then link system "$word" FAC279
  else link system "$word" 8AF1CD; fi
  end; gap 11
  for n in 0 1 2; do
    case $n in
      0) percent=$cpu label=CPU shade=75DCC5 ;;
      1) percent=$ram label=Memory shade=87A4FF ;;
      2) percent=$disk label=Disk shade=FAC279 ;;
    esac
    table "$night"; td 70 "$night"; f E6EDFF 2 "$label"; next
    bar "$percent" "$shade" 34425F 8
    echo '</td><td width="70" align="right">'; mono "$(percent_text "$percent")" FFFFFF; end
    if ((n<2)); then gap 16; fi
  done
  end
}

is_percent() { [[ $1 =~ ^([0-9]|[1-9][0-9]|100)$ ]]; }
percent_text() { if is_percent "$1"; then printf '%s%%' "$1"; else printf 'unknown'; fi; }

bar() { # percent color background height
  local value=0
  if is_percent "$1"; then value=$1; fi
  echo "<table width='100%' role='presentation' cellpadding='0' cellspacing='0' bgcolor='#$3'><tr>"
  if (( value > 0 )); then echo "<td height='$4' width='$value%' bgcolor='#$2'></td>"; fi
  if (( value < 100 )); then echo "<td height='$4' width='$((100-value))%'></td>"; fi
  echo '</tr></table>'
}

gauge() { # name percent color
  table "$panel"; echo '<td>'; f "$text" 2 "$1"; echo '</td><td align="right">'; mono "$(percent_text "$2")" "$ink"; end; gap 5
  bar "$2" "$3" E8EDF5 7
}

health() {
  table "$panel"; echo '<td>'; b 'Host resources' "$ink" 4; echo '</td><td align="right">'; checked "$mTime" "$mAge"; end; gap 16
  gauge CPU "$cpu" "$mint"; gap 13
  gauge Memory "$ram" "$cyan"; gap 13
  gauge 'Disk · /var' "$disk" "$gold"
  if [[ $uptime =~ ^[0-9]+$ ]]; then
    gap 13; dim "Ubuntu has been running for $((uptime/86400))d $((uptime%86400/3600))h $((uptime%3600/60))m"
  fi
}

counts() {
  local i word='Unapproved ports' number=$offPolicy
  if [[ -z $pTime ]]; then number='?'; elif (( offPolicy == 1 )); then word='Unapproved port'; fi
  table "$panel" 0
  for i in 0 1 2 3; do
    if ((i>0)); then space 2 "$line"; fi
    td '25%'; card 13
    case $i in
      0) b "$pending" "$ink" 5; echo ' &nbsp; '; link open 'Open' ;;
      1) b "$ack" "$cyan" 5; echo ' &nbsp; '; link review 'Acknowledged' ;;
      2) b "$resolved" "$mint" 5; echo ' &nbsp; '; link closed 'Resolved' ;;
      3) b "$number" "$gold" 5; echo ' &nbsp; '; link listeners "$word" ;;
    esac
    end
  done
  end
}

ports() {
  local i name
  grid PORT 'BIND ADDRESS' SERVICE POLICY
  for ((i = 0; i < ports; i++)); do
    if [[ $page == listeners && ${portMatch[i]} == 1 ]]; then continue; fi
    row
    if (( portMatch[i] )); then
      mono "${portNumber[i]}" "$text"; next; mono "${portAddress[i]}"; next
      dim "$(port_name "${portAddress[i]}" "${portNumber[i]}")"; next; f "$mint" 2 Approved
    else
      mono "${portNumber[i]}" "$gold"; next; mono "${portAddress[i]}" "$text"; next; f "$ink" 2 'Not on the approved list'; next
      if (( portAlert[i] )); then link "id:${portAlert[i]}" "Unapproved · #${portAlert[i]}" "$gold"
      else f "$gold" 2 Unapproved; fi
    fi
    finish
  done
  if [[ -z $pTime ]]; then echo '<tr><td colspan="4">'; dim 'No data yet.'; finish
  elif [[ $page == listeners ]] && (( ! offPolicy )); then
    echo '<tr><td colspan="4">'; f "$mint" 2 '✓ &nbsp; Every listening port is approved.'; finish
  fi
  closegrid
}

network() {
  local rows first here peer name old
  card; tab network "All listeners · $ports"; tab listeners "Off policy · $offPolicy"; end
  section 'TCP listeners' alerts 'View alerts →'; ports
  card; checked "$pTime" "$pAge"; gap 6
  dim 'A bind address shows where a service listens. Firewall rules and routing determine who can reach it.'; end
  if [[ $page != network ]]; then return 0; fi

  gap; section 'Active remote sessions'
  rows=$(query "SELECT (SELECT MIN(o.sample_utc) FROM network_connections o WHERE o.server_id = n.server_id
        AND o.sample_utc > n.sample_utc - INTERVAL 1 DAY
        AND o.local_endpoint = n.local_endpoint AND o.peer_endpoint = n.peer_endpoint),
      n.local_endpoint, n.peer_endpoint FROM network_connections n
    WHERE n.server_id = $SERVER AND n.state <> 'NONE'
      AND n.sample_utc = (SELECT sample_utc FROM network_connections WHERE server_id = $SERVER ORDER BY sample_utc DESC LIMIT 1)
      AND n.peer_endpoint NOT LIKE '127.%' AND n.peer_endpoint NOT LIKE '[::1]%'
    ORDER BY n.local_endpoint, n.peer_endpoint LIMIT 50") || rows=''
  grid 'FIRST SEEN · UTC' SERVICE 'REMOTE ADDRESS' DIRECTION
  while IFS=$'\t' read -r first here peer; do
    if [[ -z $first ]]; then continue; fi
    name='' old=Outgoing
    if [[ " ${portNumber[*]-} " == *" ${here##*:} "* ]]; then
      old=Incoming name=$(port_name '' "${here##*:}"); name=${name:-Port ${here##*:}}
    else name="Remote port $(esc "${peer##*:}")"; fi
    row; mono "$(short_time "$first" full)"; next; b "$name" "$text" 2; next; mono "$(esc "${peer%:*}")"; next; dim "$old"; finish
  done <<< "$rows"
  if [[ -z $rows ]]; then echo '<tr><td colspan="4">'; dim 'No remote connection in the last check.'; finish; fi
  closegrid; card; checked "$nTime" "$nAge"; end
}

system() {
  local i name state stamp good word
  card; health; end; gap
  section 'Service checks'
  grid SERVICE PURPOSE 'LAST CHECK · UTC' STATE
  for ((i = 0; i < services; i++)); do
    row; b "${serviceName[i]}" "$text" 2; next; dim "${serviceRole[i]}"; next
    if [[ -n $vTime ]]; then mono "$(short_time "$vTime" full)"; else dim '-'; fi
    next
    case ${serviceState[i]} in
      '')              f "$gold" 2 '● Unknown' ;;
      not-installed)   f "$gold" 2 '● Not set up yet' ;;
      active)          if is_current "$vAge"; then f "$mint" 2 '● Running'; else f "$gold" 2 '● Running at the last check'; fi ;;
      inactive|failed) f "$red" 2 '● Stopped' ;;
      *)               f "$gold" 2 "● $(esc "${serviceState[i]}")" ;;
    esac
    finish
  done
  closegrid; gap

  section 'Monitoring scripts'
  grid SCRIPT 'LAST RUN · UTC' RESULT 'LAST SUCCESS · UTC'
  while IFS=$'\t' read -r name state stamp good; do
    if [[ -z $name ]]; then continue; fi
    name=${name#worker-}
    row; b "$(esc "$name")_monitor.sh" "$text" 2; next; mono "$(short_time "$stamp" full)"; next
    if [[ $state == ok ]]; then f "$mint" 2 '● OK'; else f "$red" 2 '● Failed'; fi
    next; if [[ $good == - ]]; then dim never; else mono "$(short_time "$good" full)"; fi
    finish
  done <<< "$workerRows"
  if [[ -z $workerRows ]]; then echo '<tr><td colspan="4">'; dim 'main.sh has not run yet.'; finish; fi
  closegrid
}

# ---------------------------------------------------------------- alerts

# SQL that reads alerts. $1 marks the rows, $2 chooses and sorts them.
alert_sql() {
  local where=$2 order=$3
  printf "SELECT '%s', a.alert_id, a.rule_id, a.subject, a.opened_utc, a.severity, a.status,
    COUNT(l.event_id), COALESCE(TIMESTAMPDIFF(SECOND, MIN(l.time_utc), MAX(l.time_utc)), 0),
    COALESCE(MIN(l.account), '-'), COUNT(DISTINCT l.account),
    a.policy_version
    FROM security_alerts a
    LEFT JOIN alert_events e ON e.alert_id = a.alert_id
    LEFT JOIN authentication_logs l ON l.event_id = e.event_id
    WHERE %s GROUP BY a.alert_id ORDER BY %s;" "$1" "$where" "$order"
}

# Read the counters, the chosen alerts and the most urgent unresolved alert.
# Position 0 is the urgent alert. The list starts at position 1.
load_alerts() {
  local where=${1:-1=1} totals=${2:-1=1} rows kind id rule subject opened severity state events span account accounts version i
  rows=$(query "SELECT 'S', a.status, COUNT(*) FROM security_alerts a WHERE $totals GROUP BY a.status;
    $(alert_sql P "a.status <> 'resolved'" "CASE a.status WHEN 'open' THEN 0 ELSE 1 END,
      CASE a.severity WHEN 'critical' THEN 0 WHEN 'high' THEN 1 WHEN 'medium' THEN 2 ELSE 3 END,
      a.opened_utc DESC, a.alert_id DESC LIMIT 1")
    $(alert_sql A "$where" 'a.opened_utc DESC, a.alert_id DESC LIMIT 100')") || return 1
  pending=0 ack=0 resolved=0 shown=0 urgent=0
  while IFS=$'\t' read -r kind id rule subject opened severity state events span account accounts version; do
    case $kind in
      S) case $id in open) pending=$rule ;; acknowledged) ack=$rule ;; resolved) resolved=$rule ;; esac
         continue ;;
      P) i=0 urgent=1 ;;
      A) shown=$((shown+1)); i=$shown ;;
      *) continue ;;
    esac
    aId[i]=$id aRule[i]=$rule aSubject[i]=$(esc "$subject") aOpened[i]=$opened aLevel[i]=$severity
    aEvents[i]=$events aSpan[i]=$span aAccount[i]=$(esc "$account") aAccounts[i]=$accounts
    aVersion[i]=$(esc "$version") aMark[i]=''; if [[ $version == demo ]]; then aMark[i]=' &nbsp; · &nbsp; sample'; fi
    case $state in open) aState[i]=0 ;; acknowledged) aState[i]=1 ;; *) aState[i]=2 ;; esac
    case $rule in
      SSH-01) aName[i]='Repeated SSH login failures' ;;
      NET-01) aName[i]='Unapproved TCP listener' ;;
      SYS-01) aName[i]='Disk almost full' ;;
      RES-01) aName[i]='High CPU or memory use' ;;
      SVC-01) aName[i]='A service stopped' ;;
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
    link "id:${aId[i]}" "<b>${aName[i]}</b>" "$ink" '' 3; gap 3; mono "#${aId[i]} &nbsp; · &nbsp; ${aSubject[i]}${aMark[i]}"
    echo '</td><td align="right" nowrap>'; status "$i"; gap 3; mono "$(short_time "${aOpened[i]}") UTC"; end
  done
  if (( shown == 0 )); then rule; card; f "$mint" 3 '✓ &nbsp; No alerts yet.'; end; fi
}

queue() {
  local i
  grid SEVERITY INCIDENT SOURCE UTC STATUS
  for ((i = 1; i <= shown; i++)); do
    if (( i % 2 )); then row; else row F6F8FB; fi
    badge "$i"; next; link "id:${aId[i]}" "${aName[i]}" "$ink" '' 3; gap 3; mono "#${aId[i]}${aMark[i]}"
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

# Logins for each 15 minutes. The chart ends now if the login check is current.
# Otherwise it ends at the newest record, so old data never looks like "0 failed logins".
chart() {
  local bars=24 rows kind slot good bad i newest='' last=0 sumGood=0 sumBad=0 top=1 size time clock stride=8 upto
  local pass=() fail=()
  if [[ $page == hour ]]; then bars=4 stride=1; fi
  upto='(SELECT MAX(time_utc) FROM authentication_logs)'
  if is_current "$authAge"; then upto='UTC_TIMESTAMP()'; fi
  rows=$(query "SELECT 'N', $upto, FLOOR(TIMESTAMPDIFF(SECOND, '1970-01-01', $upto) / 900);
    SELECT 'C', FLOOR(TIMESTAMPDIFF(SECOND, '1970-01-01', time_utc) / 900) AS slot,
      SUM(CASE WHEN result = 'PASS' THEN 1 ELSE 0 END), SUM(CASE WHEN result = 'FAIL' THEN 1 ELSE 0 END)
      FROM authentication_logs
      WHERE time_utc > $upto - INTERVAL 7 HOUR
      GROUP BY slot") || rows=''
  for ((i = 0; i < bars; i++)); do pass[i]=0 fail[i]=0; done
  while IFS=$'\t' read -r kind slot good bad; do
    if [[ $kind == N ]]; then
      if [[ $good =~ ^[0-9]+$ ]]; then newest=$slot last=$good; fi
      continue
    fi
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
  gap 5
  if is_current "$authAge"; then dim "Up to now · $(short_time "$newest") UTC"
  elif [[ -n $newest ]]; then dim "Up to the last record · $(short_time "$newest") UTC"; else dim 'No login records yet'; fi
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
    RES-01)
      what='CPU or memory use stayed above 90% for three checks in a row.'
      why='Rule RES-01 ignores one short peak. It opens an alert only when the high use continues.'
      finding='Find the program that used the CPU or memory, for example with top.' ;;
    SVC-01)
      what='A required service was running and has stopped.'
      why='Rule SVC-01 compares each check with the earlier ones. A service that was never set up does not open an alert.'
      finding='Check that the service is running again, and why it stopped.' ;;
    *)
      what='A monitoring rule opened this alert.' why="Rule $(esc "$rule")." finding='Review the evidence.' ;;
  esac

  link alerts '← All alerts'; gap 12
  split
  table "$panel" 14; td 83; badge "$i"; next; status "$i"; echo '</td><td align="right">'
  mono "$(short_time "${aOpened[1]}") UTC &nbsp; · &nbsp; #$id${aMark[1]}"; end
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
  other; card 20; mono "RULE &nbsp; / &nbsp; SSH-01 &nbsp; · &nbsp; ${aVersion[1]}" "$cyan"; gap 10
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
  local rows good=0 bad=0 netText=unknown serviceText=unknown label='All saved records' csv=export.cgi file name found=0
  if [[ -n $from ]]; then label="$from to $to UTC" csv="export.cgi?from=$from&amp;to=$to"; fi
  if [[ -n $pTime ]]; then netText="$offPolicy of $ports TCP listeners outside policy · $(short_time "$pTime") UTC"; fi
  if [[ -n $vTime ]]; then serviceText="$servicesUp of $services running · $(short_time "$vTime") UTC"; fi
  rows=$(query "SELECT COALESCE(SUM(CASE WHEN result = 'PASS' THEN 1 ELSE 0 END), 0),
    COALESCE(SUM(CASE WHEN result = 'FAIL' THEN 1 ELSE 0 END), 0) FROM authentication_logs WHERE $(period_sql time_utc)") || rows='unknown unknown'
  read -r good bad <<< "$rows"
  table "$green" 18; echo '<td>'; b 'Security report'; gap 6
  dim "$label · $total incidents"
  echo '</td><td align="right">'
  printf '<a download="sentinelbash-alerts.csv" href="%s">' "$csv"; b '↓ Download CSV' "$mint"; echo '</a>'; end
  card; echo '<form action="reports.cgi" method="get"><label>'; f "$text" 2 'From '
  printf '<input type="date" name="from" value="%s" required></label> &nbsp; <label>' "$from"; f "$text" 2 'to '
  printf '<input type="date" name="to" value="%s" required></label> &nbsp; <button type="submit">Show period</button>' "$to"
  if [[ -n $from ]]; then echo ' &nbsp; '; link reports 'Show everything'; fi
  echo '</form>'; end
  gap; grid CATEGORY SUMMARY
  row; dim 'Incident status'; next; f "$ink" 3 "$pending open · $ack acknowledged · $resolved resolved"; finish
  row; dim 'SSH authentication'; next; f "$ink" 3 "$good successful logins · $bad failed attempts"; finish
  row; dim 'Network policy'; next; f "$ink" 3 "$netText"; finish
  row; dim 'Host services'; next; f "$ink" 3 "$serviceText"; finish; closegrid

  gap; section 'Saved daily and weekly reports'
  grid REPORT 'STARTS ON' FILE
  for file in $(cd "$REPORT_DIR" 2> /dev/null && ls -1 | sort -t- -k2 -r | head -n 30); do
    if [[ ! $file =~ ^((daily|weekly)-(20[0-9]{2}-[01][0-9]-[0-3][0-9]))\.html$ ]]; then continue; fi
    name=${BASH_REMATCH[1]} found=1
    row; b "${BASH_REMATCH[2]}" "$text" 2; next; mono "${BASH_REMATCH[3]}"; next
    printf '<a href="saved_report.cgi?name=%s">' "$name"; f "$cyan" 2 'Open report →'; echo '</a>'; finish
  done
  if (( ! found )); then echo '<tr><td colspan="3">'; dim 'No saved report yet.'; finish; fi
  closegrid
  gap; section 'Export preview'; queue
}

# The Reports page and the CSV file accept a period: from=2026-12-27&to=2026-12-31
REPORT_DIR=${SENTINEL_DATA:-/var/lib/sentinelbash}/reports

real_date() { [[ $1 =~ ^20[0-9]{2}-[01][0-9]-[0-3][0-9]$ && $(date -u -d "$1" +%F 2> /dev/null) == "$1" ]]; }

read_period() {
  from='' to=''
  if [[ -z ${QUERY_STRING:-} ]]; then return 0; fi
  [[ $QUERY_STRING =~ ^from=([0-9-]{10})\&to=([0-9-]{10})$ ]] || return 1
  from=${BASH_REMATCH[1]} to=${BASH_REMATCH[2]}
  real_date "$from" && real_date "$to" && [[ ! $from > $to ]]
}

# Both days are included.
period_sql() { # column
  if [[ -z $from ]]; then printf '1=1'
  else printf "%s >= '%s' AND %s < '%s' + INTERVAL 1 DAY" "$1" "$from" "$1" "$to"; fi
}

# ---------------------------------------------------------------- pages

fail_page() {
  printf 'Status: %s\r\nContent-Type: text/html; charset=UTF-8\r\n\r\n' "$1"
  printf '<!doctype html><title>SentinelBash</title><h1>%s</h1>\n' "$2"
  exit 0
}

show_page() {
  local where='1=1' totals='1=1'
  case $1 in
    reports) where=$(period_sql a.opened_utc) totals=$where ;;
    open)   where="a.status = 'open'" ;;
    review) where="a.status = 'acknowledged'" ;;
    closed) where="a.status = 'resolved'" ;;
  esac
  load_alerts "$where" "$totals" || fail_page '503 Service Unavailable' 'The database is not available'
  print_page "$1" "$2"
}

print_page() {
  load_host || fail_page '503 Service Unavailable' 'The database is not available'
  printf 'Content-Type: text/html; charset=UTF-8\r\nCache-Control: no-store\r\n\r\n'
  frame "$1" "$2"
}

# Load one alert by number, or show "Unknown alert".
load_one() {
  load_alerts "a.alert_id = $1" || fail_page '503 Service Unavailable' 'The database is not available'
  (( shown == 1 )) || fail_page '404 Not Found' 'Unknown alert'
}
