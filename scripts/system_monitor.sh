#!/usr/bin/env bash
# Save CPU, memory, disk use and uptime. PROC can point to test files.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

server=$(number_setting server.conf server_id 1 999999)
PROC=${SENTINEL_PROC:-/proc}

# The first line of /proc/stat counts how long the CPU was busy and idle since the start.
cpu_times() {
  local name user nice system idle iowait irq softirq steal _
  read -r name user nice system idle iowait irq softirq steal _ < "$PROC/stat"
  [[ $name == cpu ]] || return 1
  busy=$((user + nice + system + irq + softirq + steal)) rest=$((idle + iowait))
}

# Two readings, one second apart. The difference is the CPU use in that second.
cpu_times || stop 'system: CPU data is missing'
busy1=$busy rest1=$rest
sleep 1
cpu_times || stop 'system: CPU data is missing'
used=$((busy - busy1)) all=$((busy - busy1 + rest - rest1))
(( all > 0 && used >= 0 && used <= all )) || stop 'system: CPU data did not change'
cpu=$((100 * used / all))

memory=0 available=''
while read -r name value _; do
  case $name in MemTotal:) memory=$value ;; MemAvailable:) available=$value ;; esac
done < "$PROC/meminfo"
[[ $memory =~ ^[1-9][0-9]*$ && $available =~ ^[0-9]+$ ]] && (( available <= memory )) ||
  stop 'system: memory data is missing'
ram=$((100 * (memory - available) / memory))

disk=$(df -P /var | awk 'NR == 2 { sub("%", "", $5); print $5 }')
[[ $disk =~ ^[0-9]{1,3}$ ]] && (( disk <= 100 )) || stop 'system: disk data is missing'

read -r uptime _ < "$PROC/uptime"
uptime=${uptime%%.*}
[[ $uptime =~ ^[0-9]{1,12}$ ]] || stop 'system: uptime is missing'

name=$(hostname)
address=$(hostname -I | awk '{ print $1 }')
[[ $name =~ ^[A-Za-z0-9.-]{1,64}$ ]] || stop 'system: bad host name'
valid_ip "$address" || address=unknown

mariadb sentinelbash -e "
  INSERT INTO system_metrics (server_id, sample_utc, cpu_pct, ram_pct, disk_pct, uptime_s)
    VALUES ($server, UTC_TIMESTAMP(), $cpu, $ram, $disk, $uptime);
  UPDATE servers SET hostname = '$name', private_ip = '$address' WHERE server_id = $server" < /dev/null ||
  stop 'system: not saved'
printf 'system: cpu=%d%% memory=%d%% disk=%d%%\n' "$cpu" "$ram" "$disk"
