#!/usr/bin/env bash
# Merge REF (default origin/main) into the checked-out branch for omarchy-edge.yml.
# A conflict only in counts readme-counts.sh derives is resolved to edge's side
# (merge-counts.py) and committed; anything else stays unresolved (#2299).
# Prints the unresolved paths, one per line. Exit 0: the merge committed.
set -euo pipefail
ref=${1:-origin/main}
here=$(cd "$(dirname "$0")" && pwd)

if git merge --no-edit "$ref" >&2; then
  exit 0
fi
out=$(git diff --name-only --diff-filter=U) || exit 3
if [ -z "$out" ]; then
  echo "(no unmerged path: the merge failed some other way)"
  exit 1
fi
mapfile -t paths <<<"$out"
if python3 -I "$here/merge-counts.py" "${paths[@]}" >&2; then
  git commit -q --no-edit
  exit 0
fi
printf '%s\n' "${paths[@]}"
exit 1
