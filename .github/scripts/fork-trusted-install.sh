#!/usr/bin/env bash
# Did a maintainer install this exact fork commit from a branch of this repository? (#2169)
# Prints the run that vouches for it (exit 0) or why not (exit 1); exit 2 if GitHub did not answer.
# Fork code never runs on the self-hosted pool, so this run is the only install it gets.
# Only push and dispatch runs: a pull_request run installs the merge commit, not $sha.
set -euo pipefail
sha=${1:?usage: fork-trusted-install.sh <sha>}
repo=${GITHUB_REPOSITORY:?}
gh=${GH:-gh}

# Capture first: a failed call must not read as "no run" (CLAUDE.md §4).
runs=$("$gh" api "repos/$repo/actions/workflows/install-check.yml/runs?head_sha=$sha&status=success&per_page=50") || exit 2
ids=$(jq -r --arg repo "$repo" --arg sha "$sha" '.workflow_runs[]
  | select(.head_sha == $sha and .conclusion == "success" and .head_repository.full_name == $repo)
  | select(.event == "push" or .event == "workflow_dispatch") | .id' <<<"$runs") || exit 2

for id in $ids; do
  jobs=$("$gh" api "repos/$repo/actions/runs/$id/jobs") || exit 2
  # An irrelevant change also concludes success, having installed nothing: only the install step counts.
  step=$(jq -r '.jobs[] | select(.name == "install") | (.steps // [])[]
    | select(.name | startswith("Install onto a blank disk")) | .conclusion' <<<"$jobs") || exit 2
  if [[ $step == success ]]; then
    echo "run $id installed $sha from a branch of $repo"
    exit 0
  fi
done
echo "no install run of $sha from a branch of $repo has passed"
exit 1
