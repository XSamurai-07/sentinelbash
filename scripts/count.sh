#!/usr/bin/env bash
set -eu
failed=0
while IFS=$'\t' read -r stamp source account result; do
  if [[ $result == FAIL ]]; then
    ((failed+=1))
  fi
done < tests/login-sample.tsv
mkdir -p data
printf 'failed=%d\n' "$failed" > data/login-summary.txt
