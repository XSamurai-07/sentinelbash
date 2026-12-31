#!/usr/bin/env bash
# Small functions shared by the import, rule, sender and receiver scripts.
export LC_ALL=C
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
DATA_DIR=${SENTINEL_DATA:-/var/lib/sentinelbash}
PORT=${SENTINEL_PORT:-9090}   # The tests use another folder and port.

stop() { printf '%s\n' "$1" >&2; exit 1; }

# Read one whole number from a config file and check its limits.
number_setting() { # file name minimum maximum
  local value
  value=$(sed -n "s/^$2=\([0-9]\{1,6\}\)\$/\1/p" "$ROOT/config/$1" | head -n 1)
  [[ -n $value ]] && (( 10#$value >= $3 && 10#$value <= $4 )) ||
    { printf 'Bad setting %s in %s\n' "$2" "$1" >&2; return 1; }
  printf '%s' "$((10#$value))"
}

# Read one short name from a config file.
name_setting() { # file name
  local value
  value=$(sed -n "s/^$2=\([A-Za-z0-9._-]\{1,32\}\)\$/\1/p" "$ROOT/config/$1" | head -n 1)
  [[ -n $value ]] || { printf 'Bad setting %s in %s\n' "$2" "$1" >&2; return 1; }
  printf '%s' "$value"
}

# A real UTC date and time: 2026-12-31 10:00:05
valid_time() {
  local days=(0 31 28 31 30 31 30 31 31 30 31 30 31) y m d
  [[ $1 =~ ^(20[0-9]{2})-(0[1-9]|1[0-2])-([0-3][0-9])\ ([01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]$ ]] || return 1
  y=$((10#${BASH_REMATCH[1]})) m=$((10#${BASH_REMATCH[2]})) d=$((10#${BASH_REMATCH[3]}))
  if (( y % 4 == 0 && (y % 100 != 0 || y % 400 == 0) )); then days[2]=29; fi
  (( d >= 1 && d <= days[m] ))
}

# An IPv4 address, or text that has the shape of an IPv6 address.
valid_ip() {
  local part='(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])'
  [[ $1 =~ ^$part\.$part\.$part\.$part$ ]] && return 0
  [[ $1 == *:*:* && $1 =~ ^[0-9a-f:.]{2,45}$ ]]
}
