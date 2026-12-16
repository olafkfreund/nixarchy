#!/usr/bin/env bash
set -euo pipefail

script=$1 fixtures=$2 stub=$3
mkdir -p config bin
export XDG_CONFIG_HOME="$PWD/config"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME=test GIT_COMMITTER_NAME=test
export GIT_AUTHOR_EMAIL=test@example.invalid GIT_COMMITTER_EMAIL=test@example.invalid
export STATUS_FIXTURES="$fixtures" STATUS_CALLS="$PWD/calls"
ln -s "$stub" bin/gh
export PATH="$PWD/bin:$PATH" GH_REPO=o/r

git init -q --bare --initial-branch=main origin.git
origin_git() { git --git-dir=origin.git "$@"; }
empty_tree=$(origin_git mktree </dev/null)
base=$(origin_git commit-tree "$empty_tree" -m base)
origin_git update-ref refs/heads/main "$base"
draft=$(printf '%s\n' '---' 'status: draft' '---' | origin_git hash-object -w --stdin)
approved=$(printf '%s\n' '---' 'status: approved' '---' | origin_git hash-object -w --stdin)
intents=$(printf '100644 blob %s\tzz-draft-intent.md\n100644 blob %s\tzz-approved-intent.md\n' "$draft" "$approved" | origin_git mktree)
specs=$(printf '100644 blob %s\tzz-approved-spec.md\n' "$approved" | origin_git mktree)
tree=$(printf '040000 tree %s\tintent\n040000 tree %s\tspec\n' "$intents" "$specs" | origin_git mktree)
topic=$(origin_git commit-tree "$tree" -p "$base" -m artifacts)
origin_git update-ref refs/heads/topic "$topic"
# A branch with no history in common with main: skipped, never fatal.
orphan=$(origin_git commit-tree "$tree" -m orphan)
origin_git update-ref refs/heads/zz-orphan "$orphan"
# Fetched once, then deleted on the remote: a stale ref the report must not list.
gone=$(origin_git commit-tree "$tree" -p "$base" -m gone)
origin_git update-ref refs/heads/zz-gone "$gone"
git clone -q --single-branch "$PWD/origin.git" work
git -C work config remote.origin.fetch '+refs/heads/*:refs/remotes/origin/*'
git -C work fetch -q origin
origin_git update-ref -d refs/heads/zz-gone

fails=0
fail() { printf 'FAIL %s\n' "$*" >&2; fails=$((fails + 1)); }
run() {
  : > "$STATUS_CALLS"
  rc=0
  (cd work && STATUS_FAIL=$1 bash "$script") > report || rc=$?
}
has() { grep -qF -- "$2" report || fail "$1: missing $2"; }
lacks() { if grep -qF -- "$2" report; then fail "$1: unexpected $2"; fi; }
exit_is() { [[ $rc == "$2" ]] || fail "$1: expected exit $2, got $rc"; }

run ''
exit_is a 0
has a '#23 zz-open-pr [zz-branch] draft, MERGEABLE, checks: SUCCESS, auto-merge: on'
has a 'zz-edge-issue'
has a 'zz-held-issue (held)'
lacks a 'zz-edge-issue (held)'
lacks a '[zz-gone]'
has a 'zz-edge-run #10: success'
has a 'zz-draft-intent.md [topic] waiting for approval'
has a 'zz-approved-intent.md [topic] next: spec'
lacks a 'zz-approved-spec.md'
lacks a 'zz-orphan'
lacks a 'UNAVAILABLE: Artifacts'
has a 'zz-inflight-run'
has a 'zz-busy-runner: busy'
lacks a UNAVAILABLE

printf '%s\n' graphql 'actions/workflows/omarchy-edge.yml/runs?per_page=1' \
  'actions/runs?status=in_progress' actions/runners | LC_ALL=C sort > expected
LC_ALL=C sort "$STATUS_CALLS" > actual
if ! diff -u expected actual; then fail 'c: expected exactly one request of each identity'; fi

run graphql
exit_is b 2
has b 'UNAVAILABLE: Pull requests (gh exit 17)'
has b 'UNAVAILABLE: Edge issues (gh exit 17)'
lacks b '  none'
has b 'zz-edge-run'
has b 'zz-inflight-run'
has b 'zz-busy-runner: busy'
has b 'zz-draft-intent.md'

run actions/runners
exit_is d 2
has d 'UNAVAILABLE: Runners (gh exit 17)'
[[ $(grep -c '^UNAVAILABLE:' report) == 1 ]] || fail 'd: only Runners should be unavailable'
lacks d '  none'
has d 'zz-open-pr'
has d 'zz-edge-issue'
has d 'zz-edge-run'
has d 'zz-inflight-run'
has d 'zz-draft-intent.md'

[[ $fails == 0 ]] || exit 1
printf 'status-command: cases a–d passed\n'
