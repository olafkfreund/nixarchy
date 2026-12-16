#!/usr/bin/env bash
set -euo pipefail

status_exit=0
unavailable() {
  local gh_exit=$? section
  status_exit=2
  for section in "$@"; do
    printf 'UNAVAILABLE: %s (gh exit %s)\n' "$section" "$gh_exit"
  done
}

repo=${GH_REPO:-olafkfreund/nixarchy}
# shellcheck disable=SC2016
query='query($owner: String!, $name: String!) {
  repository(owner: $owner, name: $name) {
    pullRequests(first: 100, states: OPEN) {
      pageInfo { hasNextPage }
      nodes {
        number title isDraft headRefName mergeable
        autoMergeRequest { enabledAt }
        commits(last: 1) { nodes { commit { statusCheckRollup { state } } } }
      }
    }
    publishing: issues(first: 100, states: OPEN, labels: ["omarchy-edge"]) {
      pageInfo { hasNextPage }
      nodes { number title }
    }
    held: issues(first: 100, states: OPEN, labels: ["omarchy-edge-held"]) {
      pageInfo { hasNextPage }
      nodes { number title }
    }
  }
}'

graphql_reply=$(gh api graphql -f query="$query" -f owner="${repo%/*}" -f name="${repo#*/}" 2>/dev/null) || {
  unavailable 'Pull requests' 'Edge issues'
  graphql_reply=
}
if [[ -n $graphql_reply ]]; then
  jq -r '.data.repository |
    "Pull requests",
    (if (.pullRequests.nodes | length) == 0 then "  none" else
      (.pullRequests.nodes[] |
        "  #\(.number) \(.title) [\(.headRefName)] \(if .isDraft then "draft, " else "" end)\(.mergeable), checks: \(.commits.nodes[0].commit.statusCheckRollup.state // "none"), auto-merge: \(if .autoMergeRequest then "on" else "off" end)")
    end),
    (if .pullRequests.pageInfo.hasNextPage then "  more open pull requests on GitHub" else empty end),
    "Edge issues",
    ((.held.nodes | map(. + {held: true})) + .publishing.nodes | unique_by(.number) |
      if length == 0 then "  none" else .[] | "  #\(.number) \(.title)\(if .held then " (held)" else "" end)" end),
    (if (.publishing.pageInfo.hasNextPage or .held.pageInfo.hasNextPage) then "  more open edge issues on GitHub" else empty end)' <<<"$graphql_reply"
fi

edge_reply=$(gh api "repos/$repo/actions/workflows/omarchy-edge.yml/runs?per_page=1" 2>/dev/null) || {
  unavailable 'Latest edge run'
  edge_reply=
}
if [[ -n $edge_reply ]]; then
  jq -r '"Latest edge run",
    (.workflow_runs[0] | if . == null then "  none" else
      "  \(.name) #\(.run_number): \(.conclusion // .status)"
    end)' <<<"$edge_reply"
fi

inflight_reply=$(gh api "repos/$repo/actions/runs?status=in_progress" 2>/dev/null) || {
  unavailable 'CI in flight'
  inflight_reply=
}
if [[ -n ${inflight_reply:-} ]]; then
  jq -r '"CI in flight",
    (.workflow_runs | if length == 0 then "  none" else
      .[] | "  \(.name) #\(.run_number) [\(.head_branch)]"
    end),
    (if .total_count > (.workflow_runs | length) then "  more in-flight runs on GitHub" else empty end)' <<<"$inflight_reply"
fi

runners_reply=$(gh api "repos/$repo/actions/runners" 2>/dev/null) || {
  unavailable 'Runners'
  runners_reply=
}
if [[ -n $runners_reply ]]; then
  jq -r '"Runners",
    (.runners | if length == 0 then "  none" else
      .[] | "  \(.name): \(if .busy then "busy" else .status end)"
    end),
    (if .total_count > (.runners | length) then "  more runners on GitHub" else empty end)' <<<"$runners_reply"
fi

artifacts() {
  local cutoff branches ref updated ahead paths artifact state found=0
  git fetch -q --prune origin || return
  cutoff=$(date -d '30 days ago' +%s) || return
  branches=$(git for-each-ref --format='%(refname) %(committerdate:unix)' refs/remotes/origin/) || return
  while read -r ref updated; do
    [[ $ref && $ref != refs/remotes/origin/HEAD && ${updated:-0} -ge $cutoff ]] || continue
    ahead=$(git rev-list --count "origin/main..$ref") || return
    [[ $ahead -gt 0 ]] || continue
    # An unrelated-history branch (no merge base) has no artifacts against main.
    git merge-base origin/main "$ref" >/dev/null 2>&1 || continue
    paths=$(git -c core.quotePath=false diff --name-only --diff-filter=AM "origin/main...$ref" -- intent spec plan 2>/dev/null) || return
    while IFS= read -r artifact; do
      [[ $artifact ]] || continue
      state=$(git show "$ref:$artifact" | awk '
        $0 == "---" { frontmatter = NR == 1 }
        frontmatter && /^status: / { print $2 }
      ') || return
      case $state in
        draft) state='waiting for approval' ;;
        approved)
          # Approved and moving on: only an intent still waiting for its spec is news.
          if [[ $artifact != intent/* ]] || git cat-file -e "$ref:spec/${artifact#intent/}" 2>/dev/null; then
            continue
          fi
          state='next: spec'
          ;;
        '') continue ;;
      esac
      printf '  %s [%s] %s\n' "$artifact" "${ref#refs/remotes/origin/}" "$state"
      found=1
    done <<<"$paths"
  done <<<"$branches"
  if [[ $found == 0 ]]; then printf '  none\n'; fi
}

printf 'Artifacts\n'
artifacts || { printf 'UNAVAILABLE: Artifacts (git or local command failed)\n'; status_exit=2; }
exit "$status_exit"
