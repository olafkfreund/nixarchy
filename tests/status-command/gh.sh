#!/usr/bin/env bash
set -euo pipefail

[[ $1 == api ]] || exit 99
request=${2#repos/o/r/}
printf '%s\n' "$request" >> "$STATUS_CALLS"
[[ $request != "$STATUS_FAIL" ]] || exit 17
case $request in
  graphql) fixture=graphql ;;
  'actions/workflows/omarchy-edge.yml/runs?per_page=1') fixture=edge ;;
  'actions/runs?status=in_progress') fixture=inflight ;;
  actions/runners) fixture=runners ;;
  *) exit 99 ;;
esac
cat "$STATUS_FIXTURES/$fixture.json"
