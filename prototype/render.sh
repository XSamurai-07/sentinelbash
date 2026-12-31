#!/usr/bin/env bash
# Offline interface study. Run bash render.sh from the directory containing this file.
# The only changing input is a fixed demo path (a = SSH, b = port).
set -eu
case $0 in */*) cd -- "${0%/*}";; esac
[[ -d views ]] || mkdir -p views
bg=EFF2F6 panel=FFFFFF ink=131C34 line=DCE3EE
text=293752 muted=53637B mint=07674D green=DEF7EC cyan=2449BF
red=B72A30 wine=FFE8E5 gold=8E490A amber=FFF0CF
brand=2D4DD6 night=111A33 sky=B8CAFF coral=EB553F
font='Segoe UI, Arial, sans-serif'
code='Consolas, Courier New, monospace'
# Use HTML presentation attributes for this course's no-stylesheet constraint.
f() { printf '<font face="%s" color="#%s" size="%s">%s</font>' "${4:-$font}" "$1" "$2" "$3"; }
dim() { f "$muted" 2 "$1"; }
mono() { f "${2:-$muted}" 2 "$1" "$code"; }
b() { f "${2:-$ink}" "${3:-3}" "<b>$1</b>"; }
gap() { printf '<table role="presentation" cellspacing="0" cellpadding="0"><tr><td height="%s"></td></tr></table>\n' "${1:-16}"; }
table() { printf '<table role="presentation" width="%s" cellspacing="0" cellpadding="%s" bgcolor="#%s"><tr valign="%s">\n' "${3:-100%}" "${2:-0}" "$1" "${4:-middle}"; }
td() { printf '<td width="%s" align="%s" bgcolor="#%s">' "$1" "${3:-left}" "${2:-$panel}"; }
end() { echo '</td></tr></table>'; }
space() { printf '</td><td width="%s" bgcolor="#%s"></td>' "${1:-16}" "${2:-$bg}"; }
# Filenames come from the menu, never from submitted input.
url() {
    local dest=$1 step=${2-$path}
    if [[ $dest == index && -z $step ]]; then printf '%sindex.html' "$up"
    else printf '%s%s%s.html' "$base" "$step" "$dest"; fi
}
link() {
    printf '<a href="'; url "$1" "${4-$path}"; printf '">'
    f "${3:-$cyan}" "${5:-2}" "$2"; printf '</a>'
}
tag() {
    printf '<table role="presentation" cellpadding="4" cellspacing="0" bgcolor="#%s"><tr><td>' "$3"
    b "&nbsp;$1&nbsp;" "$2" 2
    end
}
rule() { echo "<table width='100%' role='presentation' cellspacing='0' cellpadding='0'><tr><td height='1' bgcolor='#$line'></td></tr></table>"; }
section() {
    table "$panel" 14; echo '<td>'; b "$1" "$ink" 4
    if [[ $# -gt 1 ]]; then echo '</td><td align="right">'; link "$2" "$3"; fi
    end
}
card() { table "$panel" "${1:-16}"; echo '<td>'; }
grid() {
    echo "<table width='100%' bgcolor='#$panel' cellpadding='11' cellspacing='0'><thead><tr align='left' bgcolor='#EDF1FA'>"
    for heading in "$@"; do echo '<th scope="col">'; mono "$heading" 465774; echo '</th>'; done
    echo '</tr></thead><tbody>'
}
row() { echo "<tr bgcolor='#${1:-$panel}'><td>"; }
next() { echo '</td><td>'; }
finish() { echo '</td></tr>'; }
closegrid() { echo '</tbody></table>'; }
# The emblem is a tiny grid of HTML cells. No images or external assets.
shield() {
    local pattern c i
    echo '<table role="presentation" cellspacing="0" cellpadding="0">'
    for pattern in 0011100 1111222 1122222 1211122 1222122 0111220 0012200 0002000; do
        printf '<tr>'
        for ((i=0;i<7;i++)); do
            case ${pattern:i:1} in 0) c=$night;; 1) c=FFFFFF;; 2) c=7C99FF;; esac
            printf '<td width="4" height="4" bgcolor="#%s"></td>' "$c"
        done
        echo '</tr>'
    done
    echo '</table>'
}
menu() {
    echo '<td width="8%" align="center" nowrap>'
    if [[ $active == "$1" ]]; then
        table 304997 8; echo '<td align="center" nowrap aria-current="page">'; b "$2" FFFFFF 2; end
    else link "$1" "$2" DCE6FF; fi
    echo '</td>'
}
navbar() {
    echo '<header><nav aria-label="Workspace">'
    table "$night"; echo '<td align="center" height="66">'
    table "$night" 0 '94%'; td 39 "$night"; shield
    echo '</td><td width="23%" nowrap>'; b Sentinel FFFFFF 5; b Bash A4B9FF 5; echo '&nbsp; &nbsp;</td>'
    menu index Overview; menu alerts Alerts; menu logins Logins; menu network Network
    menu system System; menu history History; menu reports Reports
    echo '<td width="16%" align="right" nowrap>'; mono '● ONLINE' 74E5C3; gap 2; f DCE6FF 2 'ubuntu-lab'
    end; end; echo '</nav></header>'
}
frame() {
    local page=$1 label=$2
    active=$page
    case $page in
      hour) active=index;;
      open|review|closed|ssh|port|disk|replay*) active=alerts;;
      failures) active=logins;;
      listeners) active=network;;
    esac
    base=''; up='../'
    if [[ -z $path && $page == index ]]; then base=views/; up=''; fi
    echo "<!doctype html><html lang='en'><head><meta charset='utf-8'><title>$label | SentinelBash</title><meta name='viewport' content='width=device-width,initial-scale=1'></head>"
    echo "<body bgcolor='#$bg' text='#$text' link='#$cyan' vlink='#$cyan' leftmargin='0' topmargin='0' marginwidth='0' marginheight='0'>"
    navbar
    echo '<table role="presentation" width="94%" align="center" cellspacing="0" cellpadding="0"><tr><td><main>'
    gap 18
    table "$bg"; echo '<td><div role="heading" aria-level="1">'; b "$label" "$ink" 6; echo '</div>'
    echo '</td><td align="right">'; mono '27 DEC 2026 &nbsp; / &nbsp; 15:00 UTC'; echo ' &nbsp; &nbsp; '; b 'DEMO' "$cyan" 2
    end; gap 16
    case $page in replay*) replay;; *) "$page";; esac
    gap 16; rule; gap 10
    echo '<footer>'; table "$bg"; echo '<td>'; dim 'SentinelBash &nbsp; / &nbsp; Sample data &nbsp; · &nbsp; 192.168.1.100'
    echo '</td><td align="right">'; link index 'Restart demo' "$cyan" ''; end; echo '</footer>'; gap
    echo '</main></td></tr></table></body></html>'
}
# Calls to action are normal links inside colored table cells.
action() {
    printf '<table role="presentation" bgcolor="#%s" cellspacing="0" cellpadding="10"><tr><td align="center" nowrap>' "${3:-$brand}"
    link "$1" "<b>&nbsp; $2 &nbsp;</b>" FFFFFF
    end
}
# Select the first unreviewed incident, then work through acknowledged ones.
spotlight() {
    local i=0 accent=$coral
    if ((a==2 && b==2)); then i=2; accent=078863
    elif ((a==2 || (a==1 && b==0))); then i=1; accent=E59531; fi
    table "$panel"; td 6 "$accent"; next; card 20
    if ((i==2)); then
        mono 'QUEUE CLEAR' "$mint"; gap 10; b 'All three alerts reviewed' "$ink" 5
        gap 8; f "$text" 3 'Port 8080 remains outside policy. Closing the alert leaves the listener unchanged.'
        gap 18; action reports 'Review report →'
    else
        table "$panel"; echo '<td>'
        if ((states[i]==0)); then mono "PRIORITY REVIEW &nbsp; / &nbsp; #$((104-i))" "${severityColor[i]}"
        else mono "IN PROGRESS &nbsp; / &nbsp; #$((104-i))" "$cyan"; fi
        echo '</td><td align="right">'; mono "${eventTimes[i]} UTC"; end
        gap 8
        if ((i==0)); then
            b '5 failed SSH logins in 4m 18s' "$ink" 5
            gap 6; f "$text" 3 'Source '; mono '192.168.1.50' "$ink"; f "$text" 3 ' &nbsp;·&nbsp; Account '; b 'admin' "$ink" 3
            gap 18; table "$panel"; echo '<td>'; action ssh 'Investigate #104 &nbsp; →'
            echo '</td><td align="right">'; link replay1 'Replay 5 attempts ▷'; end
        else
            b 'A new listener on TCP port 8080' "$ink" 5
            gap 6; f "$text" 3 'The test web service is listening on every IPv4 interface.'
            gap 18; table "$panel"; echo '<td>'; action port 'Investigate #103 &nbsp; →'
            echo '</td><td align="right">'; link network 'Compare ports →'; end
        fi
    fi
    end; end
}
# The stacked columns are two table cells per interval. A zero count gets no cell.
success=(2 3 1 2  4 2 3 1  2 1 1 3  2 4 2 3  1 1 2 1  2 0 1 1)
failure=(0 0 1 0  0 0 0 0  1 0 0 0  0 0 0 1  0 0 0 0  0 0 0 5)
chart() {
    local lo=0 stride=1 i j v z
    table "$panel"; echo '<td>'; b 'SSH logins' "$ink" 4
    echo '</td><td align="right">'
    if [[ $page == hour ]]; then
        lo=20; b '1 h' "$mint" 2; echo ' &nbsp; '; link index '6 h'
    else link hour '1 h'; echo ' &nbsp; '; b '6 h' "$mint" 2; fi
    end; gap 14
    if ((lo==0)); then v=45; z=8; else v=4; z=5; fi
    f "$cyan" 2 "■ &nbsp;$v successful"; echo ' &nbsp; &nbsp; '; f "$red" 2 "■ &nbsp;$z failed"; dim ' &nbsp; · &nbsp; 15 min intervals'
    gap 12
    echo '<table width="100%" role="img" aria-label="SSH logins per 15 minutes. Five failures in the final interval." cellpadding="0" cellspacing="0"><tr valign="bottom">'
    for ((i=lo; i<24; i++)); do
        printf -v time '%02d:%02d' "$((9+i/4))" "$((i%4*15))"
        printf '<td align="center" width="%s" height="96" title="%s UTC · %s successful, %s failed">' "$((100/(24-lo)))%" "$time" "${success[i]}" "${failure[i]}"
        echo '<table role="presentation" width="65%" cellpadding="0" cellspacing="0">'
        if ((failure[i])); then echo "<tr><td height='$((failure[i]*16))' bgcolor='#$red'></td></tr>"; fi
        if ((success[i])); then echo "<tr><td height='$((success[i]*16))' bgcolor='#4664D7'></td></tr>"; fi
        echo '</table></td>'
    done
    echo '</tr></table>'; rule; gap 6
    table "$panel"
    if ((lo==0)); then stride=8; fi
    for ((j=lo;j<24;j+=stride)); do
        printf -v time '%02d:%02d' "$((9+j/4))" "$((j%4*15))"
        echo '<td>'; mono "$time"; echo '</td>'
    done
    echo '</tr></table>'
    gap 14; link failures 'All failed logins · 6 h →'
}
gauge() {
    table "$panel"; echo '<td>'; f "$text" 2 "$1"; echo '</td><td align="right">'; mono "$2%" "$ink"; end; gap 5
    echo "<table role='presentation' width='100%' cellpadding='0' cellspacing='0' bgcolor='#E8EDF5'><tr><td bgcolor='#$3' width='$2%' height='7'></td><td></td></tr></table>"
}
health() {
    b 'Host resources' "$ink" 4; gap 16
    gauge CPU 28 "$mint"; gap 13
    gauge Memory 62 "$cyan"; gap 13
    gauge 'Disk · /var' 74 "$gold"
}
# Split layout makes evidence and follow-up actions visible together.
split() { table "$bg" 0 '100%' top; td '64%'; }
other() { space 18; td '34%' "${1:-$panel}"; }
host() {
    local n percent shade label
    table "$night" 18; echo '<td>'
    table "$night"; echo '<td>'; b 'Host health' FFFFFF 4
    echo '</td><td align="right">'; link system '4 / 4 services up →' 8AF1CD; end; gap 11
    for n in 0 1 2; do
        case $n in
            0) percent=28; label=CPU; shade=75DCC5;;
            1) percent=62; label=Memory; shade=87A4FF;;
            2) percent=74; label=Disk; shade=FAC279;;
        esac
        table "$night"; td 70 "$night"; f E6EDFF 2 "$label"
        next
        echo "<table width='100%' role='presentation' cellpadding='0' cellspacing='0' bgcolor='#34425F'><tr><td height='8' width='$percent%' bgcolor='#$shade'></td><td></td></tr></table>"
        echo '</td><td width="46" align="right">'; mono "$percent%" FFFFFF; end
        if ((n<2)); then gap 16; fi
    done
    end
}
counts() {
    table "$panel" 0
    local i
    for i in 0 1 2 3; do
        if ((i>0)); then space 2 "$line"; fi
        td '25%'; card 13
        case $i in
          0) b "$pending" "$ink" 5; echo ' &nbsp; '; link open 'Open';;
          1) b "$ack" "$cyan" 5; echo ' &nbsp; '; link review 'Acknowledged';;
          2) b "$resolved" "$mint" 5; echo ' &nbsp; '; link closed 'Resolved';;
          3) b '1' "$gold" 5; echo ' &nbsp; '; link listeners 'Unapproved port';;
        esac
        end
    done
    end
}
index() {
    split; spotlight; other "$night"; host; end; gap 18
    counts; gap 18
    split; section 'Recent incidents' alerts 'View all →'
    inbox
    other; card 16; chart; end; end
}
inbox() {
    local i
    for i in 0 1 2; do
        rule
        table "$panel" 11
        td 78; badge "$i"; next
        link "${eventPages[i]}" "<b>${eventNames[i]}</b>" "$ink" "$path" 3; gap 3; mono "#$((104-i)) &nbsp; · &nbsp; ${origins[i]}"
        echo '</td><td align="right" nowrap>'; status "$i"; gap 3; mono "${eventTimes[i]} UTC"; end
    done
}
hour() { index; }
stateLabel=(Open Acknowledged Resolved)
stateColor=("$gold" "$cyan" "$mint")
eventNames=('Repeated SSH login failures' 'Unapproved TCP listener' 'Disk usage above 85%')
eventPages=(ssh port disk)
eventTimes=(14:54 14:25 12:08)
origins=('192.168.1.50' '0.0.0.0:8080' '/var')
levels=(High Medium Low)
severityColor=("$red" "$gold" "$cyan")
severityBg=("$wine" "$amber" E5EEFF)
badge() { tag "${levels[$1]}" "${severityColor[$1]}" "${severityBg[$1]}"; }
status() { local val=${states[$1]}; f "${stateColor[val]}" 2 "● &nbsp;${stateLabel[val]}"; }
queue() {
    local i matches=0
    grid SEVERITY INCIDENT SOURCE UTC STATUS
    for i in 0 1 2; do
        case "$1" in
            active) if ((states[i]==2)); then continue; fi;;
            all) ;;
            *) if [[ ${states[i]} != "$1" ]]; then continue; fi;;
        esac
        ((matches+=1))
        if ((matches%2)); then row; else row F6F8FB; fi
        badge "$i"; next; link "${eventPages[i]}" "${eventNames[i]}" "$ink" "$path" 3
        next; mono "${origins[i]}" "$text"; next; mono "${eventTimes[i]}"; next; status "$i"; finish
    done
    if ((matches==0)); then echo '<tr><td colspan="5">'; f "$mint" 3 '✓ &nbsp; No alerts in this view.'; echo ' &nbsp; '; link alerts 'See all alerts'; finish; fi
    closegrid
}
tab() {
    if [[ "$page" == "$1" ]]; then b "$2" "$mint" 2
    else link "$1" "$2" "$text"; fi
    echo ' &nbsp; &nbsp; '
}
list() {
    card; tab alerts 'All · 3'; tab open "Open · $pending"; tab review "Acknowledged · $ack"; tab closed "Resolved · $resolved"; end
    queue "$1"; gap; link history 'Activity history →'
}
alerts() { list all; }
open() { list 0; }
review() { list 1; }
closed() { list 2; }

loginRows() {
    local t
    grid 'TIME · UTC' ACCOUNT 'SOURCE IP' RESULT
    for t in 14:54:20 14:53:49 14:52:15 14:51:41 14:50:02; do
        row; mono "$t"; next; b admin "$text" 2; next; mono 192.168.1.50 "$ink"; next; f "$red" 2 'Failed'; finish
    done
    if [[ $page == logins ]]; then row; mono '14:46:01'; next; b operator "$text" 2; next; mono '192.168.1.20' "$ink"; next; f "$mint" 2 'Success'; finish; fi
    if [[ $page == failures ]]; then
        for t in 12:55:11 11:09:25 09:35:16; do
            row; mono "$t"; next; b operator "$text" 2; next; mono '192.168.1.20' "$ink"; next; f "$red" 2 'Failed'; finish
        done
    fi
    closegrid
}
logins() {
    card; tab logins 'Recent attempts · 15 min'; tab failures 'Failed only · 6 h'; end
    if [[ $page == failures ]]; then section '8 failed attempts' ssh 'View alert #104 →'
    else section 'SSH events · last 15 minutes' ssh 'View alert #104 →'; fi
    loginRows; gap; link index '← View six-hour chart'
}
failures() { logins; }
ports() {
    grid PORT 'BIND ADDRESS' SERVICE POLICY
    row; mono 8080 "$gold"; next; mono '0.0.0.0' "$text"; next; f "$ink" 2 'Test web service'; next; link port 'Unapproved · #103' "$gold"; finish
    if [[ $page == network ]]; then
        for p in 22 80 9090; do
            row; mono "$p" "$text"; next
            if [[ $p == 9090 ]]; then mono '127.0.0.1'; else mono '192.168.1.100'; fi
            next
            case $p in 22) dim SSH;; 80) dim Apache;; 9090) dim 'Alert receiver';; esac
            next; f "$mint" 2 Approved; finish
        done
    fi
    closegrid
}
network() {
    card; tab network 'All listeners · 4'; tab listeners 'Off policy · 1'; end
    section 'TCP listeners' port 'Review #103 →'; ports
    card; dim 'A bind address shows where a service listens. Firewall rules and routing determine who can reach it.'; end
    if [[ $page == network ]]; then
        gap; section 'Active remote sessions'; grid 'CONNECTED · UTC' SERVICE CLIENT ACCOUNT
        row; mono '14:46'; next; b SSH "$text" 2; next; mono '192.168.1.20'; next; dim operator; finish; closegrid
    fi
}
listeners() { network; }
system() {
    card; health; end; gap; section 'Service checks'
    grid SERVICE PURPOSE 'LAST CHECK' STATE
    local i
    local names=('Apache' 'MariaDB' 'SSH' 'SentinelBash receiver')
    local roles=('Web interface' 'Security data' 'Remote logins' 'Local alerts')
    for i in 0 1 2 3; do row; b "${names[i]}" "$text" 2; next; dim "${roles[i]}"; next; mono '15:00 UTC'; next; f "$mint" 2 '● Running'; finish; done
    closegrid; gap; link disk 'Review disk recovery · #102 →'
}
incident() {
    local i=$1 token=$2 cur=${states[$1]} prompt
    local reasons=('The operator confirmed a scheduled test. There was no successful login from this address in the sample.' 'The lab owner confirmed the test service. The port stays flagged until its configuration or policy changes.' 'Disk use returned to 74%, below the 85% warning threshold.')
    local descriptions=('Five SSH attempts to sign in as admin failed in 4 min 18 sec.' 'A service bound to all IPv4 interfaces on a port outside the approved list.' 'Disk usage on /var reached 88% at 12:08 UTC.')
    link alerts '← All alerts'; gap 12
    split
    table "$panel" 14; td 83; badge "$i"; next; status "$i"; echo '</td><td align="right">'; mono "${eventTimes[i]} UTC &nbsp; · &nbsp; ubuntu-lab"; end
    rule; card; f "$ink" 3 "${descriptions[i]}"; gap 9; mono "SOURCE &nbsp; ${origins[i]}"; end
    rule
    case $i in
        0) section 'SSH evidence' replay1 'Replay attempts ▷'; loginRows;;
        1) section 'Listener evidence' network 'Compare ports →'; ports;;
        2) section 'Recovery evidence' system 'Host resources →'; card; gauge '12:08 UTC · above threshold' 88 "$red"; gap; gauge '12:18 UTC · recovered' 74 "$mint"; end;;
    esac
    card; echo '<details><summary>'; b 'Why this alert fired' "$cyan" 2; echo '</summary>'; gap 8
    case $i in
        0) dim 'Rule SSH-01 counts failed logins by source IP over five minutes. Five failures trigger review. This alone does not prove a compromise.';;
        1) dim 'Policy NET-01 permits TCP 22 and 80 on the lab address and 9090 on loopback. A listening port alone cannot establish external reachability.';;
        2) dim 'Rule SYS-01 opens an alert above 85% usage. It closes automatically when usage falls back below the threshold.';;
    esac
    echo '</details>'; end
    other; card 18; b 'Investigation' "$ink" 4; gap 12
    table "$panel"
    local j color
    for j in 0 1 2; do
        if ((j>0)); then space 4 "$panel"; fi
        color=$line; if ((j<=cur)); then color=$brand; fi
        printf '<td width="33%%" height="6" bgcolor="#%s">' "$color"
    done
    end; gap 13; mono "STEP $((cur+1)) / 3" "$cyan"; gap 8
    if ((cur==2)); then
        b '✓ &nbsp; Resolved' "$mint"; gap 10; f "$text" 3 "${reasons[i]}"; gap 16; link history 'View activity history →'
    else
        if ((cur==0)); then
            prompt="Acknowledge #$((104-i))"
            b 'Review the evidence'; gap 8; f "$text" 3 'Acknowledge this incident to take ownership. It stays in the queue until you resolve it.'
        else
            prompt='Resolve as reviewed'
            b 'Review the finding'; gap 8; f "$text" 3 "${reasons[i]}"
        fi
        gap 18
        printf '<form action="'; url "$page" "$path$token"; printf '" method="get">'
        if ((cur==1)); then
            echo '<label><input type="checkbox" required>'; f "$text" 2 'I reviewed the finding'; echo '</label>'; gap 12
        fi
        printf '<button type="submit">%s</button></form>' "$prompt"
    fi
    gap 19; rule; gap 14; link index 'Back to overview'; end; end
}
ssh() { incident 0 a; }
port() { incident 1 b; }
disk() { incident 2 c; }
history() {
    section 'Activity history' reports 'Daily report →'; grid 'ORDER' ACTOR ACTIVITY INCIDENT
    local k token idx action before
    for ((k=${#path}-1;k>=0;k--)); do
        token=${path:k:1}; before=${path:0:k}; idx=0
        if [[ $token == b ]]; then idx=1; fi
        if [[ $before == *"$token"* ]]; then action='Resolved after review'; else action=Acknowledged; fi
        row; mono "Step $((k+1))"; next; dim operator; next; f "$mint" 2 "$action"; next; link "${eventPages[idx]}" "#$((104-idx))"; finish
    done
    for idx in 0 1 2; do
        if ((idx==2)); then row; mono '12:18 UTC'; next; dim monitor; next; dim 'Disk recovered to 74%'; next; link disk '#102'; finish; fi
        row; mono "${eventTimes[idx]} UTC"; next; dim monitor; next; f "$text" 2 "${eventNames[idx]}"; next; link "${eventPages[idx]}" "#$((104-idx))"; finish
    done
    closegrid
}
reports() {
    table "$green" 18; echo '<td>'; b 'Security report · 27 Dec 2026'; gap 6
    dim '09:00–15:00 UTC · ubuntu-lab · 3 incidents'
    echo '</td><td align="right">'
    printf '<a download="sentinelbash-alerts.csv" href="%salerts.csv">' "$path"; b '↓ Download CSV' "$mint"; echo '</a>'; end
    gap; grid CATEGORY SUMMARY
    row; dim 'Incident status'; next; f "$ink" 3 "$pending open · $ack acknowledged · $resolved resolved"; finish
    row; dim 'SSH authentication'; next; f "$ink" 3 '45 successful logins · 8 failed attempts'; finish
    row; dim 'Network policy'; next; f "$ink" 3 '1 of 4 TCP listeners outside policy'; finish
    row; dim 'Host services'; next; f "$ink" 3 '4 running · 0 stopped'; finish; closegrid
    gap; section 'Export preview'; queue all
}

# Five static frames, using the same records and timestamps as the event log.
attempts=(14:50:02 14:51:41 14:52:15 14:53:49 14:54:20)
replay() {
    local current=${page#replay} j fill inkColor
    link ssh '← Back to alert #104'; gap 14
    split; card 20; mono 'HISTORICAL REPLAY &nbsp; / &nbsp; SSH'; gap 12
    b 'One source, five attempts' "$ink" 5; gap 8
    f "$text" 3 '192.168.1.50 &nbsp; → &nbsp; admin@ubuntu-lab'
    gap 25
    table "$panel"; for ((j=1;j<=5;j++)); do
        if ((j>1)); then space 5 "$panel"; fi
        if ((j==current)); then fill=$red; inkColor=FFFFFF
        elif ((j<current)); then fill=$wine; inkColor=$red
        else fill=$bg; inkColor=$muted; fi
        td '19%' "$fill" center
        gap 14
        if ((j==current)); then b "$j" "$inkColor" 4
        else link "replay$j" "$j" "$inkColor" "$path" 4; fi
        gap 6; mono "${attempts[j-1]}" "$inkColor"; gap 14
    done; end; gap 20
    table "$panel"; echo '<td>'
    if ((current>1)); then link "replay$((current-1))" '← Previous attempt'; else dim 'First attempt'; fi
    echo '</td><td align="right">'
    if ((current<5)); then action "replay$((current+1))" 'Next attempt →'
    else action ssh 'Inspect alert #104 →'; fi
    end; end
    other; card 20; mono 'RULE &nbsp; / &nbsp; SSH-01' "$cyan"; gap 10
    b "$current of 5 failures" "$ink" 5; gap 10
    f "$text" 3 'Trigger when a single source records five failures within five minutes.'
    gap 20; rule; gap 14
    if ((current==5)); then
        b 'Alert triggered' "$red"; gap 6; dim '14:54:20 UTC · 4 min 18 sec since the first failure.'
    else
        b 'Below threshold' "$mint"; gap 6; dim "Failures remaining before an alert: $((5-current))."
    fi
    end; end
    gap; card; dim 'Replay shows the original login events. Your current investigation status stays unchanged.'; end
}

# Each action advances to a static page. Preserve order in the history, even if
# both incidents are reviewed. The first click acknowledges, the second closes.
pages=(index hour alerts open review closed ssh port disk logins failures network listeners system history reports replay1 replay2 replay3 replay4 replay5)
titles=('Security overview' 'Security overview' 'Alerts' 'Alerts' 'Alerts' 'Alerts' '#104 · SSH login failures' '#103 · TCP listener' '#102 · Disk usage' 'Authentication' 'Authentication' 'Network exposure' 'Network exposure' 'System health' 'Audit log' 'Reports' 'Login replay' 'Login replay' 'Login replay' 'Login replay' 'Login replay')
build() {
    local path=$1 a b i target
    a=${path//b/}; b=${path//a/}; a=${#a}; b=${#b}
    states=("$a" "$b" 2)
    pending=$(( (a==0)+(b==0) ))
    ack=$(( (a==1)+(b==1) ))
    resolved=$((3-pending-ack))
    for i in "${!pages[@]}"; do
        target="views/$path${pages[i]}.html"
        if [[ -z $path && $i == 0 ]]; then target=index.html; fi
        frame "${pages[i]}" "${titles[i]}" > "$target"
    done
    {
        echo 'id,time_utc,severity,event,source,status'
        for i in 0 1 2; do
            echo "$((104-i)),2026-12-27 ${eventTimes[i]},${levels[i]},${eventNames[i]},${origins[i]},${stateLabel[states[i]]}"
        done
    } > "views/${path}alerts.csv"
    if ((a<2)); then build "${path}a"; fi
    if ((b<2)); then build "${path}b"; fi
}
build ''
