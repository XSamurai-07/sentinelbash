#!/usr/bin/env bash
# The tests of step 16. Run in Ubuntu:   sudo /opt/sentinelbash/tests/run_tests.sh
# They use invented data in temporary databases, another folder and other ports.
# The real database, alerts and receiver are not changed. T17 (restart) is done by hand.
set -u
shopt -u patsub_replacement 2> /dev/null   # "&" is a normal character in replacements
export LC_ALL=C
APP=/opt/sentinelbash
[[ $(id -u) == 0 ]] || { echo 'Run it with sudo' >&2; exit 1; }
work=$(mktemp -d /tmp/sentinel-tests.XXXXXX)
chmod 700 "$work"

finish_all() {
  local n
  for n in 1 2 3; do /usr/bin/mariadb -e "DROP DATABASE IF EXISTS sentinelbash_lab$n"; done
  rm -rf -- "${work:?}"
  if (( paused )); then systemctl start sentinel-monitor.timer; fi
}
paused=0
trap finish_all EXIT

# The real monitor would see the test ports and open real alerts, so it pauses during the tests.
if systemctl is-active -q sentinel-monitor.timer; then
  paused=1
  systemctl stop sentinel-monitor.timer
  while [[ $(systemctl is-active sentinel-monitor.service) == activating ]]; do sleep 0.5; done
fi

# Each group of tests gets its own database, folder, port and pretend commands.
lab() { # number
  LAB=$work/$1 DB=sentinelbash_lab$1
  export LAB DB SENTINEL_DATA=$LAB/data SENTINEL_PORT=$((9190 + $1))
  mkdir -p "$LAB/bin" "$LAB/data/"{queue,reports,sessions}
  /usr/bin/mariadb -e "DROP DATABASE IF EXISTS $DB; CREATE DATABASE $DB CHARACTER SET utf8mb4"
  { grep -vE '^(CREATE DATABASE|USE) ' "$APP/database/schema.sql"
    grep -v '^USE ' "$APP/database/sample.sql"; } | /usr/bin/mariadb "$DB"
  # The scripts ask for "sentinelbash" and get the temporary database.
  cat > "$LAB/bin/mariadb" <<'X'
#!/bin/bash
args=(); for a; do [[ $a == sentinelbash ]] && a=$DB; args+=("$a"); done
exec /usr/bin/mariadb "${args[@]}"
X
  chmod +x "$LAB/bin/mariadb"
  export PATH=$LAB/bin:$PATH
}
fake() { printf '#!/bin/bash\n%s\n' "$2" > "$LAB/bin/$1"; chmod +x "$LAB/bin/$1"; }
sql() { /usr/bin/mariadb -N -B "$DB" -e "$1"; }
receiver_on() { "$APP/sockets/alert_receiver.sh" > "$LAB/receiver.log" 2>&1 & RECEIVER=$!; sleep 0.7; }
receiver_off() { pkill -P "$RECEIVER"; kill "$RECEIVER" 2> /dev/null; wait "$RECEIVER" 2> /dev/null; }
say() { printf '%s\n' "$1" > "/dev/tcp/127.0.0.1/$SENTINEL_PORT"; sleep 0.6; }

check() { # number name expected real
  local word=PASS
  if [[ $3 != "$4" ]]; then word=FAIL; fi
  printf '%s|%s|%s|%s|%s\n' "$1" "$2" "$word" "$3" "$4"
}

failures() { # address, then the seconds after 10:00:00
  local address=$1 s; shift
  for s in "$@"; do printf '2026-12-20 10:%02d:%02d\t%s\tadmin\tFAIL\n' "$((s/60))" "$((s%60))" "$address"; done
}
alerts_for() { sql "SELECT COUNT(*) FROM security_alerts WHERE subject = '$1'"; }

group_events() {
  lab 1; receiver_on
  local file=$LAB/five.tsv a b before
  failures 198.51.100.1 0 60 120 180 258 > "$file"
  # count.sh reads tests/login-sample.tsv in the current folder, so it works on a copy.
  mkdir -p "$LAB/tests"
  a=$(cd "$LAB" && cp "$file" tests/login-sample.tsv && "$APP/scripts/count.sh" && cat data/login-summary.txt)
  b=$(cd "$LAB" && sed '5s/FAIL/PASS/' "$file" > tests/login-sample.tsv && "$APP/scripts/count.sh" && cat data/login-summary.txt)
  check T01 'Files' 'failed=5 then failed=4' "$a then $b"

  before=$(sql 'SELECT COUNT(*) FROM security_alerts')
  a=$(printf '2026-12-20 09:00:00\t198.51.100.9\tstudent\tPASS\n' | "$APP/scripts/import_events.sh" -)
  "$APP/scripts/alert_manager.sh" > /dev/null 2>&1
  check T02 'Login event' 'new=1, new alerts 0' "${a%% *}, new alerts $(( $(sql 'SELECT COUNT(*) FROM security_alerts') - before ))"

  { cat "$file"; failures 198.51.100.2 0 60 120 180 300; failures 198.51.100.3 0 60 120 180 301; } |
    "$APP/scripts/import_events.sh" - > /dev/null
  "$APP/scripts/alert_manager.sh" > "$LAB/manager.log" 2>&1
  check T03 'Limit' '258s=1 300s=1 301s=0' \
    "258s=$(alerts_for 198.51.100.1) 300s=$(alerts_for 198.51.100.2) 301s=$(alerts_for 198.51.100.3)"

  a=$("$APP/scripts/import_events.sh" "$file")
  "$APP/scripts/alert_manager.sh" > /dev/null 2>&1
  check T04 'Duplicates' 'new=0, records 5, alerts 1' "${a%% *}, records $(sql "SELECT COUNT(*) FROM
    authentication_logs WHERE peer_ip = '198.51.100.1'"), alerts $(alerts_for 198.51.100.1)"

  # One valid message by hand, sent twice.
  failures 198.51.100.4 0 10 20 30 40 | "$APP/scripts/import_events.sh" - > /dev/null
  a='V2;evt900001;SSH-01;1;2026-12-20T10:00:40Z;198.51.100.4;5;2026-12-20T10:00:00Z;2026-12-20T10:00:40Z'
  say "$a"; say "$a"
  check T10 'Socket' 'logged yes, saved 1' "logged $(grep -q 'SAVED: evt900001' "$LAB/receiver.log" && echo yes || echo no), saved $(
    sql "SELECT COUNT(*) FROM security_alerts WHERE message_id = 'evt900001'")"

  before=$(sql 'SELECT COUNT(*) FROM security_alerts')
  say 'V2;evt900002;SSH-01'
  say 'V9;evt900003;SSH-01;1;2026-12-20T10:00:40Z;198.51.100.4;5;2026-12-20T10:00:00Z;2026-12-20T10:00:40Z'
  say "V2;evt900004;SSH-01;1;2026-12-20T10:00:40Z;1' OR '1;5;2026-12-20T10:00:00Z;2026-12-20T10:00:40Z"
  say "$(printf 'A%.0s' {1..400})"
  b=$(web update_alert POST '' 'id=104&action=delete&csrf=TOKEN' | status_of)
  check T12 'Bad input' 'rejected 4, form 400, new alerts 0' "rejected $(grep -c REJECTED "$LAB/receiver.log"), form $b, new alerts $((
    $(sql 'SELECT COUNT(*) FROM security_alerts') - before ))"

  receiver_off
  failures 198.51.100.5 0 10 20 30 40 | "$APP/scripts/import_events.sh" - > /dev/null
  "$APP/scripts/alert_manager.sh" > /dev/null 2>&1; a=$?
  b=$(alerts_for 198.51.100.5)
  receiver_on; "$APP/sockets/alert_sender.sh" > /dev/null 2>&1
  check T11 'Receiver off' 'error 1, saved 0, after retry 1' "error $a, saved $b, after retry $(alerts_for 198.51.100.5)"
  receiver_off
}

group_monitors() {
  lab 2; receiver_on
  local a b c start_a start_b
  # Pretend commands, so the tests can choose what the system looks like.
  fake ss '[[ -f $LAB/ss_broken ]] && exit 1
[[ $* == *-l* ]] && { echo "LISTEN 0 80 127.0.0.1:3306 0.0.0.0:*"; [[ -f $LAB/open8080 ]] && echo "LISTEN 0 1 0.0.0.0:8080 0.0.0.0:*"; }; exit 0'
  fake df 'echo header; echo "/dev/x 100 1 1 $(cat $LAB/disk)% /"'
  fake systemctl 'echo LoadState=loaded; if [[ -f $LAB/apache_off && $* == *apache2* ]]; then echo ActiveState=inactive; else echo ActiveState=active; fi'
  rule() { sql "SELECT COUNT(*) FROM security_alerts WHERE policy_version <> 'demo' AND rule_id = '$1'"; }

  touch "$LAB/open8080"; "$APP/scripts/port_monitor.sh" > /dev/null; "$APP/scripts/alert_manager.sh" > /dev/null 2>&1
  check T05 'Policy' '0.0.0.0:8080' "$(sql "SELECT GROUP_CONCAT(subject) FROM security_alerts
    WHERE policy_version <> 'demo' AND rule_id = 'NET-01'")"

  a=''
  for b in 88 88 96 96 74; do
    echo "$b" > "$LAB/disk"; "$APP/scripts/system_monitor.sh" > /dev/null; "$APP/scripts/alert_manager.sh" > /dev/null 2>&1
    a+="$b%=$(sql "SELECT CONCAT(COUNT(*), MAX(severity + 0)) FROM security_alerts WHERE policy_version <> 'demo' AND rule_id = 'SYS-01'") "
  done
  # 12 = one medium alert, 14 = one critical alert
  check T06 'System' '88%=12 88%=12 96%=14 96%=14 74%=14, last reading 74' "${a% }, last reading $(
    sql 'SELECT disk_pct FROM system_metrics ORDER BY sample_utc DESC LIMIT 1')"

  "$APP/scripts/service_monitor.sh" > /dev/null; sleep 1.1
  touch "$LAB/apache_off"; "$APP/scripts/service_monitor.sh" > /dev/null; "$APP/scripts/alert_manager.sh" > /dev/null 2>&1
  a=$(rule SVC-01); b=$(web system GET | grep -c 'Stopped'); sleep 1.1
  rm "$LAB/apache_off"; "$APP/scripts/service_monitor.sh" > /dev/null
  check T07 'Service' 'alerts 1, page stopped 1, then stopped 0' "alerts $a, page stopped $b, then stopped $(web system GET | grep -c 'Stopped')"

  touch "$LAB/ss_broken"
  "$APP/scripts/main.sh" > "$LAB/main.log" 2>&1; a=$?
  b=$(grep -c ' ok$' "$LAB/main.log"); c=$(grep -c 'FAILED' "$LAB/main.log")
  # The workers overlap when the last start is before the first end.
  start_a=$(grep -oE '[0-9:.]+ -> ' "$LAB/main.log" | cut -d' ' -f1 | sort | tail -n 1)
  start_b=$(grep -oE -- '-> [0-9:.]+' "$LAB/main.log" | cut -d' ' -f2 | sort | head -n 1)
  check T13 'Parallel' 'ok 3, failed 2, exit 1, overlap yes' "ok $b, failed $c, exit $a, overlap $([[ $start_a < $start_b ]] && echo yes || echo no)"
  rm "$LAB/ss_broken"

  writer() { local n; for n in {1..50}; do ( flock 7; printf '%s-%02d\n' "$1" "$n" >> "$LAB/lines" ) 7> "$LAB/lines.lock"; done; }
  writer A & a=$!; writer B & b=$!; wait "$a" "$b"
  c=$( (flock -n 9; "$APP/scripts/main.sh" 2>&1 9>&-) 9> "$SENTINEL_DATA/monitor.lock")
  check T14 'File lock' '100 lines, 100 different, second cycle: Already running' \
    "$(wc -l < "$LAB/lines") lines, $(grep -E '^[AB]-[0-9]{2}$' "$LAB/lines" | sort -u | wc -l) different, second cycle: $c"
  receiver_off
}

# Run a page the way Apache does, with a pretend login. TOKEN is replaced by the right token.
SID=$(printf 'a%.0s' {1..64}) TOKEN=$(printf 'b%.0s' {1..64})
web() { # page method query body cookie
  local body=${4:-} id=${5:-$SID}
  body=${body//TOKEN/$TOKEN}
  printf 'operator %s 9999999999\n' "$TOKEN" > "$SENTINEL_DATA/sessions/$SID"
  printf '%s' "$body" | HTTP_COOKIE="sid=$id" REQUEST_METHOD=$2 QUERY_STRING=${3:-} CONTENT_LENGTH=${#body} \
    "$APP/cgi-bin/$1.cgi" 2>> "$LAB/web.err"
}
status_of() { local s; s=$(sed -n '1s/^Status: \([0-9]*\).*/\1/p'); echo "${s:-200}"; }

group_web() {
  lab 3
  local a b c page url bad=0 count=0 todo seen=' ' labels
  local history='SELECT COUNT(*) FROM audit_logs' state='SELECT status FROM security_alerts WHERE alert_id = 104'

  a=$(web update_alert POST '' 'id=104&action=acknowledge&csrf=wrong' | status_of)
  b=$(web update_alert POST '' "id=104&action=acknowledge&csrf=$(printf 'c%.0s' {1..64})" | status_of)
  c="no token $a, wrong token $b, status $(sql "$state"), history $(sql "$history")"
  a=0
  for page in "$APP"/cgi-bin/*.cgi; do
    page=${page##*/}; case $page in login.cgi|logout.cgi|check.cgi) continue ;; esac
    b=$(curl -s -o "$LAB/body" -w '%{http_code} %{redirect_url}' "http://127.0.0.1/cgi-bin/$page")
    if [[ $b != 303*login.html || -s $LAB/body ]]; then a=$((a + 1)); fi
  done
  check T16 'Access' 'no token 400, wrong token 403, status open, history 0, open pages 0' "$c, open pages $a"

  web update_alert POST '' 'id=104&action=acknowledge&csrf=TOKEN' > /dev/null
  web incident GET id=104 > /dev/null; web incident GET id=104 > /dev/null
  check T08 'Forms' 'acknowledged, history 1' "$(sql "$state"), history $(sql "$history")"

  web update_alert POST '' 'id=104&action=resolve&csrf=TOKEN' > /dev/null & a=$!
  web update_alert POST '' 'id=104&action=resolve&csrf=TOKEN' > /dev/null & b=$!
  wait "$a" "$b"
  check T15 'Same moment' 'resolved, history 2' "$(sql "$state"), history $(sql "$history")"

  a=$(web export GET 'from=2026-12-27&to=2026-12-27' | grep -c '^10[0-9],')
  b=$(web reports GET 'from=2026-12-27&to=2026-12-27' | grep -oE '[0-9]+ incidents|[0-9]+ open · [0-9]+ acknowledged · [0-9]+ resolved' | tr '\n' ' ')
  c=$(web export GET 'from=2026-12-28&to=2026-12-29' | grep -c '^10[0-9],')
  check T09 'Export' 'CSV 3, page 3 incidents 1 open · 0 acknowledged · 2 resolved, other days 0' "CSV $a, page ${b% }, other days $c"

  "$APP/scripts/report.sh" daily 2026-12-27 > /dev/null; "$APP/scripts/report.sh" weekly 2026-12-21 > /dev/null
  "$APP/scripts/report.sh" daily 2026-12-28 > /dev/null
  numbers() { web saved_report GET "name=$1" | grep -oE '(Failed|Successful)</TD><TD>[0-9]+' | tr -d '\n' | sed 's/<[^>]*>/ /g; s/\([0-9]\)\([A-Z]\)/\1 \2/g' | tr -s ' '; }
  a=$(web saved_report GET 'name=../../../../etc/passwd' | status_of)
  check T18 'Reports' 'daily Failed 8 Successful 1, weekly Failed 8 Successful 1, empty day -, other file 400' \
    "daily $(numbers daily-2026-12-27), weekly $(numbers weekly-2026-12-21), empty day $(numbers daily-2026-12-28)-, other file $a"

  # Follow every link, starting at the overview.
  todo='dashboard.cgi'
  while [[ -n $todo ]]; do
    url=${todo%%$'\n'*}; if [[ $todo == *$'\n'* ]]; then todo=${todo#*$'\n'}; else todo=''; fi
    if [[ -z $url || $seen == *" $url "* ]]; then continue; fi
    seen+="$url "; count=$((count + 1)); page=${url%%\?*}; a=''; if [[ $url == *\?* ]]; then a=${url#*\?}; fi
    b=$(web "${page%.cgi}" GET "${a//&amp;/&}")
    if [[ $(status_of <<< "$b") != 200 ]]; then bad=$((bad + 1)); echo "broken link: $url" >&2; fi
    if grep -qiE '<script|<style|style=|javascript:' <<< "$b"; then bad=$((bad + 1)); echo "CSS or JavaScript: $url" >&2; fi
    todo+=$'\n'$(grep -oE 'href="[a-z_]+\.cgi[^"]*"' <<< "$b" | cut -d'"' -f2 | sort -u)
  done
  menu() { grep -o '<header>.*' | sed 's/<[^>]*>/\n/g' | grep -xE 'Overview|Alerts|Logins|Network|System|History|Reports' | tr '\n' ' '; }
  labels=$(web dashboard GET | tr '\n' ' ' | menu)
  a=$(tr '\n' ' ' < "$APP/prototype/index.html" | menu)
  check T19 'Interface' 'broken 0, menu same, page errors 0' "broken $bad, menu $([[ -n $a && $a == "$labels" ]] && echo same || echo different), page errors $(wc -l < "$LAB/web.err")"
  echo "T19 followed $count links" >&2
}

# The three groups do not depend on each other, so they run at the same time.
group_events > "$work/r1" 2> "$work/e1" &
group_monitors > "$work/r2" 2> "$work/e2" &
group_web > "$work/r3" 2> "$work/e3" &
wait

printf 'SentinelBash tests, %s UTC, %s, Bash %s\n\n' "$(date -u '+%F %T')" "$(hostname)" "${BASH_VERSION%%(*}"
cat "$work"/r[123] | sort | while IFS='|' read -r number name word expected real; do
  printf '%s  %s  %s\n      expected: %s\n      real:     %s\n' "$word" "$number" "$name" "$expected" "$real"
done
printf '\npassed=%s failed=%s   (T17, restart and restore, is done by hand)\n' \
  "$(cat "$work"/r[123] | grep -c '|PASS|')" "$(cat "$work"/r[123] | grep -c '|FAIL|')"
grep -hE '^(broken|CSS|T19)' "$work"/e3
grep -hvE '^(broken|CSS|T19)|Terminated|alert_receiver.sh: line' "$work"/e[123] | head -n 15
! grep -q '|FAIL|' "$work"/r[123]
