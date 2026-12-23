#!/usr/bin/env bash
# What needs updating, and what is quietly broken. Run it nightly, or now.
#
# The repo already watches Omarchy every night and merges the bump itself. What
# it did not have was anyone watching the watchers: on 2026-08-31 and 09-01 the
# Omarchy job was killed by its own timeout -- recorded as *cancelled*, which
# `if: failure()` does not catch -- and on 09-02 it failed on a false positive.
# Three nights, no issue, no notification, and a security release left on the
# shelf. Nothing was broken about the checks; nothing was listening.
#
# So this reports rather than acts. Two questions, one table:
#
#   is anything we pin behind what upstream ships?
#   did the jobs that are supposed to answer that actually run, and pass?
#
# It is a script rather than YAML for the reason doctor.sh and verify.sh are:
# something that only ever executes on a schedule is something nobody can test.
# `nix run .#review` gives the same answer at a prompt as it does at 06:00.
#
# Usage:
#   nix run .#review              print the table
#   nix run .#review -- --report  and sync the rolling issue
#   nix run .#review -- --list-pins   what we pin, no network (checks.review-pins)
#   nix run .#review -- --carry-row NAME STATUS   one cargo carry's row
#   nix run .#review -- --carry-rows JSON   all cargo carry rows
#   nix run .#review -- --fix-edge-markers   drop the ledger markers both pins outgrew
#
# Exit status is 0 whether or not there are findings. Findings are the output,
# not an error -- the same rule verify.sh states in its own header. Only being
# unable to look is a failure.
set -uo pipefail

bold=$(printf '\033[1m')
dim=$(printf '\033[2m')
red=$(printf '\033[31m')
green=$(printf '\033[32m')
yellow=$(printf '\033[33m')
off=$(printf '\033[0m')

mode=table
case "${1-}" in
  --report) mode=report ;;
  --list-pins) mode=pins ;;
  --main-install-verdict) mode=verdict ;;
  --ci-row) mode=cirow ;;
  --list-ci) mode=listci ;;
  --rev-row) mode=revrow ;;
  --blocked-row) mode=blockedrow ;;
  --carry-row) mode=carryrow ;;
  --carry-rows) mode=carryrows ;;
  --fix-edge-markers) mode=fixmarkers ;;
  --compare-tsv) mode=comparetsv ;;
  "") ;;
  *)
    echo "usage: review [--report|--list-pins|--main-install-verdict|--list-ci|--ci-row WF HOURS NONE NOW|--rev-row ...|--blocked-row ...|--carry-row NAME STATUS|--carry-rows JSON|--compare-tsv PIN_ISO|--fix-edge-markers]" >&2
    exit 2
    ;;
esac

# Every scheduled workflow the review asks about: name, hours of silence before
# that is a finding, what no runs means, and an optional branch to count only.
# checks.review-pins asserts a row is here (--list-ci), so a dropped one is red.
ci_workflows="build.yml 192 finding
nightly.yml 30 finding
nightly-vm-image.yml 30 finding main
omarchy.yml 30 finding
update.yml 200 finding
flake-update.yml 30 finding
arm64.yml 200 finding main"

# Was main's newest install-affecting commit ever installed (#652)? A burst of
# merges evicts main's pending install job one after another, so main can carry
# commits no booted machine has run, while every PR was green on its own head.
#
# Input, newest commit first, one line per install-check run (a commit with
# none is one line of dashes):
#   sha  run-status  gate-step  install-job
# gate-step is the conclusion of "Nothing here can affect an install": success
# means the gate judged the commit irrelevant, and the install job then reports
# success having installed nothing -- so the job's conclusion alone cannot say
# whether anything was installed. Output: verdict, sha, and for a verified
# commit how many irrelevant ones sit above it.
main_install_verdict() {
  local sha status gate install cur="" above=0
  local irrelevant=0 verified=0 unreadable=0 running=0 runs=0 conclusions=""
  decide() {
    [ -n "$cur" ] || return 1
    if [ "$irrelevant" -eq 1 ]; then
      above=$((above + 1))
      return 1
    elif [ "$verified" -eq 1 ]; then
      printf 'verified\t%s\t%s\n' "$cur" "$above"
    elif [ "$unreadable" -eq 1 ]; then
      printf 'unreadable\t%s\t%s\n' "$cur" "$above"
    elif [ "$running" -eq 1 ]; then
      printf 'running\t%s\t%s\n' "$cur" "$above"
    elif [ "$runs" -eq 0 ]; then
      printf 'none\t%s\t%s\n' "$cur" "$above"
    else
      printf 'unverified\t%s\t%s\n' "$cur" "${conclusions# }"
    fi
  }
  while IFS=$'\t' read -r sha status gate install; do
    [ -n "$sha" ] || continue
    if [ "$sha" != "$cur" ]; then
      decide && return 0
      cur=$sha irrelevant=0 verified=0 unreadable=0 running=0 runs=0 conclusions=""
    fi
    [ "$status" = "-" ] && continue
    runs=$((runs + 1))
    if [ "$gate" = success ]; then
      irrelevant=1
    elif [ "$status" = error ]; then
      unreadable=1
    elif [ "$status" != completed ]; then
      running=1
    elif [ "$install" = success ]; then
      verified=1
    else
      conclusions="$conclusions $install"
    fi
  done
  decide && return 0
  printf 'undecided\t-\t%s\n' "$above"
}

if [ "$mode" = verdict ]; then
  main_install_verdict
  exit 0
fi

# Every hand-pinned package: name, the file that pins it, the GitHub repo to
# ask. Kept here rather than derived, because the point of the list is to be
# read -- a pin nobody remembers is exactly the one that goes stale.
pins=$(
  cat <<'EOF'
once	pkgs/apps/once.nix	basecamp/once
hey-cli	pkgs/apps/hey-cli.nix	basecamp/hey-cli
omacalc	pkgs/apps/omacalc.nix	omacom/omacalc
omacut	pkgs/apps/omacut.nix	omacom/omacut
omawrite	pkgs/apps/omawrite.nix	omacom/omawrite
omasnap	pkgs/apps/omasnap.nix	omacom/omasnap
owe	pkgs/apps/owe.nix	omacom/owe
folio	pkgs/apps/folio.nix	omacom/folio
omaview	pkgs/apps/omaview.nix	omacom/omaview
plain	pkgs/apps/plain.nix	omacom/plain
aether	pkgs/apps/aether.nix	omacom/aether
ttfx	pkgs/apps/ttfx.nix	omacom/ttfx
omarchy-speedtest	pkgs/apps/omarchy-speedtest.nix	omacom/omarchy-speedtest
omarchy-screensaver	pkgs/apps/omarchy-screensaver.nix	omacom/omarchy-screensaver
hype	pkgs/apps/hype.nix	omacom/hype
monologue	pkgs/apps/monologue.nix	omacom/monologue
cards	pkgs/apps/cards.nix	omacom/cards
checkmate	pkgs/apps/checkmate.nix	omacom/checkmate
omarchy-local-ai	pkgs/apps/omarchy-local-ai.nix	omacom/omarchy-local-ai
omarchy-android-control	pkgs/apps/omarchy-android-control.nix	omacom/omarchy-android-control
signed	pkgs/apps/signed.nix	omacom/signed
omarchy-hyprland-titlebars	pkgs/apps/omarchy-hyprland-titlebars.nix	omacom/omarchy-hyprland-titlebars
disktree	pkgs/apps/disktree.nix	tobi/disktree
EOF
)

pinned_version() {
  # The first `version = "x"` in the file. Every pkgs/apps/*.nix states it
  # once, at the top; the updateScripts already read it exactly this way.
  sed -n 's/.*version = "\([^"]*\)".*/\1/p' "$1" | head -1
}

if [ "$mode" = pins ]; then
  # No network, no gh, no nix: just what the tree claims to pin. This is what
  # checks.review-pins asserts on, because the way this script rots is someone
  # restructuring a `version =` line and every probe below silently reporting
  # nothing at all.
  while IFS=$'\t' read -r name file _repo; do
    [ -n "$name" ] || continue
    printf '%s\t%s\t%s\n' "$name" "$file" "$(pinned_version "$file")"
  done <<<"$pins"
  exit 0
fi

findings=0
rows=""

row() { rows="$rows| $1 | $2 | $3 | $4 |"$'\n'; }
ok() { row "$1" "$2" "$3" "ok"; }

finding() {
  row "$1" "$2" "$3" "**$4**"
  findings=$((findings + 1))
}

# One workflow's row, from gh's "<conclusion>\t<createdAt>" for its latest run.
# No runs arrives as an empty line, or as "null\tnull" when a jq filter maps over
# an empty list -- which is how release.yml's row vanished (#690): date refused
# "null" and the arithmetic error abandoned the function with no row at all.
# `none` says what no runs means: `finding` for a scheduled workflow, `ok` for
# one that runs only when somebody pushes a tag.
#
# Split by expansion, NOT by `read` (#1010). Two facts combine against it. gh's
# --jq renders a null conclusion as an EMPTY FIELD rather than the "null" the
# line above predicts, so a run in flight arrives as "\t<createdAt>" -- and tab
# is IFS *whitespace*, which `read` strips from the front, shifting every field
# left. The timestamp landed in $conclusion, $when came back empty, and
# `[ -z "$when" ]` below reported a workflow running right then as "no runs at
# all -- is the workflow disabled?". Expansion keeps an empty leading field, so
# the `null | ""` arm further down does what it already says it does.
ci_row() {
  local wf=$1 stale_hours=$2 none=$3 line=$4 now=$5 conclusion="" when="" started age
  if [ -n "$line" ]; then
    conclusion=${line%%$'\t'*}
    when=${line#*$'\t'}
  fi
  if [ -z "$line" ] || [ "$when" = null ] || [ -z "$when" ]; then
    if [ "$none" = ok ]; then
      ok "$wf" "-" "no runs retained"
    else
      finding "$wf" "-" "no runs at all" "is the workflow disabled?"
    fi
    return
  fi
  if ! started=$(date -d "$when" +%s 2>/dev/null); then
    finding "$wf" "-" "unreadable run" "gh returned createdAt '$when'"
    return
  fi
  age=$(((now - started) / 3600))
  case "$conclusion" in
    success) : ;;
    null | "")
      # Still going. Not a finding -- this job runs at 06:00 and nightly can
      # still be installing a desktop.
      ok "$wf" "${age}h ago" "still running"
      return
      ;;
    cancelled)
      # The one that went unreported for two nights. A timeout, an eviction or a
      # person: only the job's annotation says which (CLAUDE.md §6).
      finding "$wf" "${age}h ago" "cancelled" "a timeout, an eviction or by hand -- read the job's annotation"
      return
      ;;
    *)
      finding "$wf" "${age}h ago" "$conclusion" "read the run"
      return
      ;;
  esac
  if [ "$age" -gt "$stale_hours" ]; then
    finding "$wf" "${age}h ago" "last run passed" "but nothing has run for ${age}h"
  else
    ok "$wf" "${age}h ago" "$conclusion"
  fi
}

# Is OWNER or OWNER/REPO one of ours? GitHub owner names ignore case.
ours() {
  local owner=${1%%/*}
  [ "${owner,,}" = olafkfreund ]
}

# A commit pin whose newest version tag it is not behind (or that has no tags):
# is a newer upstream HEAD a finding? Only once the oldest commit we lack has
# existed too long -- that measures how long we have been behind, not the pin's
# own age. A week for somebody else's repo; 48 hours for ours, which the daily
# own-inputs job moves, so longer means it is not landing (#2395). Pure, for
# fixtures.
#   rev_row NAME OWNER AT AGE BRANCH STATUS AHEAD OLDEST_DATE NOW [NOTE]
rev_row() {
  local name=$1 owner=$2 at=$3 age=$4 branch=$5 status=$6 ahead=$7 oldest=$8 now=$9 note=${10-}
  local have="${at:0:9} (${age}d)" pre="${note:+$note; }" oldest_epoch="" limit=$((8 * 86400 - 1))
  if ours "$owner"; then limit=$((48 * 3600)); fi
  case "$status" in
    identical) ok "$name" "$have" "${pre}at $branch" ;;
    ahead)
      oldest_epoch=$(date -d "$oldest" +%s 2>/dev/null) || oldest_epoch=""
      if [ -z "$oldest_epoch" ]; then
        ok "$name" "$have" "${pre}$ahead behind $branch, date unreadable"
        return 0
      fi
      if [ $((now - oldest_epoch)) -gt "$limit" ]; then
        finding "$name" "$have" "$branch" "$ahead commits behind $branch since ${oldest%%T*}"
      else
        ok "$name" "$have" "${pre}$ahead behind $branch"
      fi
      ;;
    "") ok "$name" "$have" "${pre}not comparable" ;;
    *) finding "$name" "$have" "$branch" "pin is not on $branch" ;;
  esac
}

# A compare (JSON on stdin) as status<TAB>ahead_by<TAB>oldest-missing date.
# .commits[0] is topologically first, which can be an old branch commit merged
# later; the oldest commit we LACK is the earliest dated at or after the pin
# (PIN_ISO). Falls back to HEAD's date when none qualifies. Pure; non-zero on
# a body that is not a compare (a 404's {"message": ...}).
compare_tsv() {
  jq -r --arg pin "$1" '. as $c | "\($c.status)\t\($c.ahead_by)\t\([$c.commits[].commit.committer.date | select(. >= $pin)] | min // ($c.commits[-1].commit.committer.date // ""))"' 2>/dev/null
}

# The live path: ask GitHub for the default branch, its head, and how the pin
# compares. Every call is guarded -- this script runs under errexit.
rev_verdict() { # name repo at age pin_epoch [note]
  local name=$1 repo=$2 at=$3 age=$4 pin_epoch=$5 note=${6-} branch="" sha="" cmp="" st="" rest="" ahead="" oldest="" pin_iso=""
  pin_iso=$(date -u -d "@$pin_epoch" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null) || pin_iso=""
  branch=$(gh api "repos/$repo" --jq .default_branch 2>/dev/null) || branch=""
  [ -z "$branch" ] || sha=$(gh api "repos/$repo/commits/$branch" --jq .sha 2>/dev/null) || sha=""
  # Paged, page 1 holds the oldest commits; unpaged, GitHub sends only the newest 250.
  [ -z "$sha" ] || cmp=$(gh api "repos/$repo/compare/$at...$sha?per_page=100" 2>/dev/null | compare_tsv "$pin_iso") || cmp=""
  # By expansion, not `read`: the last field may be empty (#1010).
  st=${cmp%%$'\t'*}
  rest=${cmp#*$'\t'}
  ahead=${rest%%$'\t'*}
  oldest=${rest#*$'\t'}
  [ -n "$cmp" ] || st=""
  rev_row "$name" "${repo%%/*}" "$at" "$age" "$branch" "$st" "$ahead" "$oldest" "$(date +%s)" "$note"
}

# The blocked nixpkgs bump (flake-update.yml opens a draft PR on
# update/nixpkgs-blocked when a bump breaks something), as a row. Pure.
#   blocked_row NUMBER CREATED_AT NOW APIERR(0|1)
blocked_row() {
  local number=$1 created=$2 now=$3 apierr=$4 epoch=""
  if [ "$apierr" = 1 ]; then
    finding "nixpkgs bump" "-" "-" "cannot read pull requests"
  elif [ -z "$number" ]; then
    ok "nixpkgs bump" "-" "no blocked bump"
  else
    epoch=$(date -d "$created" +%s 2>/dev/null) || epoch=""
    if [ -n "$epoch" ] && [ $(((now - epoch) / 86400)) -le 3 ]; then
      ok "nixpkgs bump" "-" "blocked since ${created%%T*}, #$number"
    else
      finding "nixpkgs bump" "-" "#$number" "nixpkgs bump blocked since ${created%%T*}, #$number"
    fi
  fi
}

# One cargo carry's row, from its status in pkgs/cargo-system-libs.nix. Pure.
carry_row() {
  case "$2" in
    needed) ok "cargo carry: $1" "$2" "still needed" ;;
    inactive) ok "cargo carry: $1" "$2" "hook absent" ;;
    dead) finding "cargo carry: $1" "$2" "-" "nixpkgs carries the fix -- drop $1 from pkgs/cargo-system-libs.nix" ;;
    *) finding "cargo carry: $1" "${2:--}" "-" "carry status unread" ;;
  esac
}

carry_rows() {
  local names n st
  if [ -z "$1" ]; then
    finding "cargo carry" "-" "-" "carry status unread"
    return
  fi
  names=$(jq -r 'if type == "object" then keys[] else error("not an object") end' <<<"$1" 2>/dev/null) || {
    finding "cargo carry" "-" "-" "carry status unread"
    return
  }
  [ -n "$names" ] || return 0
  while IFS= read -r n; do
    st=$(jq -r --arg n "$n" '.[$n] // ""' <<<"$1" 2>/dev/null) || st=""
    carry_row "$n" "$st"
  done <<<"$names"
}

# Which ledger rows are still marked edge = "only" for no reason (#2402): what
# edge-markers.py prints for main's Omarchy, from the checkout's lock, and the
# one edge publishes. Non-zero when either lock or source cannot be read.
#   edge_markers [--fix]
edge_markers() {
  local locks lock ref srcs=()
  # On an edge checkout the lock is edge's: both sides would be edge.
  ! grep 'omarchyVersion = "edge-' flake.nix >/dev/null || return 1
  locks=("$(cat flake.lock)") || return 1
  locks+=("$(gh api -H 'Accept: application/vnd.github.raw' 'repos/olafkfreund/nixarchy/contents/flake.lock?ref=edge' 2>/dev/null)") || return 1
  for lock in "${locks[@]}"; do
    ref=$(jq -er '.nodes.omarchy.locked | select(.rev) | "github:\(.owner)/\(.repo)/\(.rev)"' <<<"$lock" 2>/dev/null) || return 1
    srcs+=("$(nix flake prefetch --json "$ref" 2>/dev/null | jq -er .storePath 2>/dev/null)") || return 1
  done
  python3 -B .github/scripts/edge-markers.py "$@" data "${srcs[@]}"
}

edge_marker_row() {
  local list markers dead
  if ! list=$(edge_markers); then
    finding "edge-only markers" "-" "-" "cannot read main's or edge's Omarchy"
    return
  fi
  markers=$(grep -c '^marker' <<<"$list") || true
  dead=$(grep -c '^dead' <<<"$list") || true
  if [ "$markers" = 0 ] && [ "$dead" = 0 ]; then
    ok "edge-only markers" "-" "all still needed"
  else
    finding "edge-only markers" "$markers old, $dead dead" "-" \
      "drop the old ones with nix run .#review -- --fix-edge-markers, then delete the rows it lists as dead"
  fi
}

if [ "$mode" = fixmarkers ]; then
  edge_markers --fix || { echo "review: cannot read main's or edge's Omarchy" >&2; exit 1; }
  exit 0
fi
if [ "$mode" = revrow ]; then
  rev_row "$2" "$3" "$4" "$5" "$6" "$7" "$8" "$9" "${10}" "${11-}"
  printf '%s' "$rows"
  exit 0
fi
if [ "$mode" = comparetsv ]; then
  compare_tsv "$2"
  exit
fi

if [ "$mode" = blockedrow ]; then
  blocked_row "$2" "$3" "$4" "$5"
  printf '%s' "$rows"
  exit 0
fi
if [ "$mode" = carryrow ]; then carry_row "$2" "${3-}"; printf '%s' "$rows"; exit 0; fi
if [ "$mode" = carryrows ]; then carry_rows "${2-}"; printf '%s' "$rows"; exit 0; fi

if [ "$mode" = listci ]; then
  printf '%s\n' "$ci_workflows"
  exit 0
fi
if [ "$mode" = cirow ]; then
  ci_row "$2" "$3" "$4" "$(cat)" "$5"
  printf '%s' "$rows"
  exit 0
fi

# ---------------------------------------------------------------- upstream --

latest_tag() {
  # A release if the project cuts them, the newest tag if it does not.
  # omacom/omacalc publishes no releases at all and answers 404, which is a
  # fact about that repo rather than an error worth reporting.
  # On a 404 gh prints the error body to STDOUT and exits non-zero, so the
  # status is the only thing worth believing: taken on emptiness alone, this
  # reported omacalc's "latest version" as a JSON blob about Not Found.
  local repo=$1 tag=""
  tag=$(gh api "repos/$repo/releases/latest" --jq .tag_name 2>/dev/null) ||
    tag=$(gh api "repos/$repo/tags" \
      --jq 'map(.name) | map(select(test("^v?[0-9]"))) | .[0] // empty' 2>/dev/null) ||
    tag=""
  printf '%s' "$tag"
}

app_row() {
  local name=$1 file=$2 repo=$3 have candidate_tag latest ordered pinned_tag status at epoch
  local dotted='^[0-9]+([.][0-9]+)*$'
  have=$(pinned_version "$file")
  # No releases to compare: a branch pin asks whether the branch has moved.
  if [[ "$have" =~ -unstable-([0-9]{4}-[0-9]{2}-[0-9]{2})$ ]]; then
    at=$(sed -n 's/.*rev = "\([0-9a-f]\{40\}\)".*/\1/p' "$file" | head -1)
    epoch=$(date -u -d "${BASH_REMATCH[1]}" +%s)
    # rev_verdict reads a failed lookup as "not comparable", which passes.
    if ! gh api "repos/$repo/compare/$at...HEAD" --jq .status >/dev/null 2>&1; then
      finding "$name" "$have" "?" "cannot reach GitHub, or the pinned commit is gone"
      return
    fi
    rev_verdict "$name" "$repo" "$at" "$((($(date +%s) - epoch) / 86400))" "$epoch"
    return
  fi
  candidate_tag=$(latest_tag "$repo")
  latest=${candidate_tag#v}
  if [ -z "$candidate_tag" ]; then
    finding "$name" "$have" "?" "cannot reach GitHub"
    return
  fi
  if [ "$have" = "$latest" ]; then
    ok "$name" "$have" "$latest"
    return
  fi
  if [[ "$have" =~ $dotted && "$latest" =~ $dotted ]]; then
    # -u collapses version ties such as 1.01 and 1.1 into a single line.
    ordered=$(printf '%s\n' "$have" "$latest" | LC_ALL=C sort -Vu)
    if [[ "$ordered" == "$have"$'\n'"$latest" ]]; then
      finding "$name" "$have" "$latest" "bump $file"
      return
    fi
    if [[ "$ordered" == "$latest"$'\n'"$have" ]]; then
      pinned_tag=$have
      if [[ "$candidate_tag" == v* ]]; then pinned_tag=v$have; fi
      if status=$(gh api "repos/$repo/compare/$candidate_tag...$pinned_tag" --jq .status 2>/dev/null) &&
        [ "$status" = ahead ]; then
        ok "$name" "$have" "$latest (pin is ahead)"
        return
      fi
    fi
  fi
  finding "$name" "$have" "$latest" "comparison indeterminate"
}

echo "${bold}Looking upstream${off}" >&2

omarchy_pin=$(grep -oE 'github:basecamp/omarchy/[^"]+' flake.nix | head -1 | cut -d/ -f3)
# The newest FINAL release: the release row below compares against it.
omarchy_latest=$(latest_tag basecamp/omarchy)
# The newest by the nightly bump's own rule, RCs included and never backwards
# (#1405), so an RC pin on main is not read as "bump" back to the last final.
omarchy_newest="" omarchy_changed=""
if newest_out=$(bash .github/scripts/omarchy-newest.sh "$omarchy_pin" 2>/dev/null); then
  omarchy_newest=$(sed -n 's/^latest=//p' <<<"$newest_out")
  omarchy_changed=$(sed -n 's/^changed=//p' <<<"$newest_out")
fi
if [ -z "$omarchy_newest" ]; then
  finding "omarchy" "$omarchy_pin" "?" "cannot reach GitHub"
elif [ "$omarchy_changed" = true ]; then
  finding "omarchy" "$omarchy_pin" "$omarchy_newest" "bump (omarchy.yml should do this nightly)"
else
  ok "omarchy" "$omarchy_pin" "$omarchy_newest"
fi

# Does the newest Omarchy's Install menu name a package no catalogue maps? The
# menu is in the source tree, so this answers "can we adopt it" without
# building anything -- and it is the question that blocked v4.0.2.
if [ -n "$omarchy_newest" ] && [ -x .github/scripts/check-menu-mapping.py ] ||
  [ -f .github/scripts/check-menu-mapping.py ]; then
  menu=$(mktemp)
  if curl -fsSL \
    "https://raw.githubusercontent.com/basecamp/omarchy/$omarchy_newest/default/omarchy/omarchy-menu.jsonc" \
    -o "$menu" 2>/dev/null; then
    if out=$(python3 .github/scripts/check-menu-mapping.py \
      "$menu" data/apps.nix data/services.nix 2>&1); then
      ok "menu rows ($omarchy_newest)" "${out#all }" "mapped"
    else
      finding "menu rows ($omarchy_newest)" "-" \
        "$(echo "$out" | grep -c '::error::') unmapped" \
        "map them in data/apps.nix"
    fi
  fi
  rm -f "$menu"
fi

while IFS=$'\t' read -r name file repo; do
  [ -n "$name" ] || continue
  app_row "$name" "$file" "$repo"
done <<<"$pins"

# ------------------------------------------------------------- consistency --

# The tag is written in TWO places, and used to be three. The third was a
# default in pkgs/omarchy-nvim/default.nix -- `omarchyVersion ? "4.0.2"` --
# removed because a default that flake.nix always overrides is inert and can
# still go stale, which is the worst pair: nothing could catch it drifting.
# The comment there explains it at length.
#
# This check went on looking for that default. The sed found nothing, compared
# the empty string against the pin, and reported "one of the three copies is
# stale" on every run since -- flagging the tree for the shape the fix had
# removed. It asserted the old model, which is what a check does when the thing
# it measures moves and it does not.
#
# So: the flake's literal must match the flake's own pin, and the nvim argument
# must stay required. A REINTRODUCED default is now the thing that could drift
# unnoticed, so that is what is watched.
nvim_default=$(sed -n 's/.*omarchyVersion ? "\([^"]*\)".*/\1/p' \
  pkgs/omarchy-nvim/default.nix | head -1)
pkg_version=$(sed -n 's/.*omarchyVersion = "\([^"]*\)".*/\1/p' flake.nix | head -1)
if [ -n "$nvim_default" ]; then
  finding "version literals" "nvim defaults to $nvim_default" "${omarchy_pin#v}" \
    "omarchy-nvim has a version default again -- inert, and able to go stale"
elif [ "$pkg_version" = "${omarchy_pin#v}" ]; then
  ok "version literals" "$pkg_version" "match the pin"
else
  finding "version literals" "flake $pkg_version" "${omarchy_pin#v}" \
    "the flake's omarchyVersion does not match its own pin"
fi

# Is what main vendors actually released? The bump merges itself, so main can
# move to a new Omarchy without anyone noticing that the newest ISO on the
# releases page still carries the old one -- release.yml only fires on a tag,
# and nothing pushes tags. Publishing an image is the one step worth a person;
# forgetting it for a fortnight is not.
release=$(gh api "repos/{owner}/{repo}/releases" \
  --jq '.[0] | "\(.tag_name)\t\(.published_at)"' 2>/dev/null)
if [ -z "$release" ]; then
  finding "release" "${pkg_version:-?}" "?" "cannot reach GitHub"
else
  IFS=$'\t' read -r rel_tag rel_when <<<"$release"
  # v4.0.1-5 -> 4.0.1: the tag is the Omarchy version plus a packaging number,
  # and release.yml already asserts that half matches what the flake vendors.
  rel_omarchy=${rel_tag#v}
  rel_omarchy=${rel_omarchy%-*}
  rel_age=$((($(date +%s) - $(date -d "$rel_when" +%s)) / 86400))
  if [ "$rel_omarchy" = "$pkg_version" ]; then
    ok "release" "$rel_tag" "vendors $pkg_version, ${rel_age}d old"
  elif [[ $pkg_version == *-* ]] && [ "$rel_omarchy" = "${omarchy_latest#v}" ]; then
    # An RC on main is never tagged: a v* tag moves `release` to every machine (#1405).
    ok "release" "$rel_tag" "newest final; main's $pkg_version is an RC, never tagged"
  else
    finding "release" "$rel_tag (Omarchy $rel_omarchy)" "main vendors $pkg_version" \
      "no ISO for it -- tag v$pkg_version-1 to publish one"
  fi
fi

# ------------------------------------------------------------------- board --

# The board is only as good as what is on it, and the thing that rots is not
# the board -- it is the habit of filing an issue and moving on. An issue with
# no milestone is invisible in every view that groups by one, so it is work
# nobody can see and nobody schedules.
#
# Checked here rather than as a build gate on purpose: a missing milestone is
# untidiness, not breakage, and failing somebody's unrelated PR over it would
# teach them to resent the board. The nightly says so once a day, and this
# issue does not close until it is dealt with -- which is the same pressure
# applied at the right person.
#
# Epics are exempt: they are the milestones' own headline, and #478 sitting in
# "Reinstall image" beside its children reads as a child of itself.
unmilestoned=$(gh issue list --state open --limit 200   --json number,milestone,labels   --jq '[.[] | select(.milestone == null)
           | select([.labels[].name] | index("epic") | not)
           | .number] | join(" ")' 2>/dev/null)
if [ -z "$unmilestoned" ]; then
  ok "board" "every open issue" "has a milestone"
else
  n=$(printf '%s' "$unmilestoned" | wc -w)
  finding "board" "$n without a milestone" "all of them" \
    "invisible in the by-feature views: $unmilestoned"
fi

# A milestone with nothing in it is a plan somebody abandoned, and it makes
# the progress bars lie by omission -- five milestones of which two are empty
# reads as less progress than three milestones all moving.
empty_ms=$(gh api "repos/{owner}/{repo}/milestones" \
  --jq '[.[] | select(.open_issues + .closed_issues == 0) | .title] | join(", ")' \
  2>/dev/null)
if [ -z "$empty_ms" ]; then
  ok "milestones" "all" "carry work"
else
  finding "milestones" "empty" "-" "nothing filed against: $empty_ms"
fi

# The quickshell override carries a DELETE THIS. Nothing tested the condition,
# so it would have outlived its reason silently.
if grep -q 'quickshell = final.quickshell.overrideAttrs' flake.nix; then
  pinned=$(sed -n '/quickshell = final.quickshell.overrideAttrs/,/};/p' flake.nix |
    sed -n 's/.*version = "\([^"]*\)".*/\1/p' | head -1)
  upstream=$(nix eval --raw nixpkgs#quickshell.version 2>/dev/null)
  if [ -z "$upstream" ]; then
    ok "quickshell override" "$pinned" "nixpkgs version unread"
  elif [ "$(printf '%s\n%s\n' "$pinned" "$upstream" | sort -V | tail -1)" = "$upstream" ]; then
    finding "quickshell override" "$pinned" "$upstream" \
      "nixpkgs caught up -- delete the override, close #35"
  else
    ok "quickshell override" "$pinned" "nixpkgs has $upstream, still needed"
  fi
fi

# Why: docs/internals/pkgs/lessons.md#cargo-system-libs-1722
if [ -f pkgs/cargo-system-libs.nix ]; then
  carry=$(nix eval --impure --json --expr "let p = (builtins.getFlake \"git+file://$PWD\").inputs.nixpkgs.legacyPackages.x86_64-linux; in (import $PWD/pkgs/cargo-system-libs.nix { inherit (p) lib; prev = p; }).status" 2>/dev/null) || carry=""
  carry_rows "$carry"
fi

edge_marker_row

# ------------------------------------------------------------------ inputs --

# The flake's own pins. Omarchy declares no versions -- its package lists are
# bare Arch names, whatever Arch shipped that day -- so there is nothing to
# match version-for-version. What matters is the other direction: Omarchy 4.x
# configures Hyprland through the Lua API that landed in 0.55, so this repo has
# to carry a Hyprland new enough to read the configs it vendors. That is a
# floor, and a floor nobody was watching.
#
# Three shapes of pin, three different questions:
#
#   rev   is there a release newer than the commit we sit on?
#   tag   is there a newer tag?
#   ref   has the branch we track actually moved lately?
#
# Age alone is not a finding. nixpkgs is eleven days old and healthy;
# nix-systems has not needed a commit in three years. A pin that stopped moving
# when it was supposed to keep moving is the thing worth saying.
echo "${bold}Reading the flake's pins${off}" >&2

inputs=$(python3 pkgs/flake-pins.py 2>/dev/null)

while IFS=$'\t' read -r name kind repo at modified; do
  [ -n "$name" ] || continue
  # omarchy has its own probe above, which also checks the menu. One pin
  # should not be able to produce two rows.
  [ "$name" = omarchy ] && continue
  age=$((($(date +%s) - modified) / 86400))
  case "$kind" in
    rev)
      # A commit is as reproducible as a tag, and sometimes ahead of every tag
      # -- hyprland is pinned past v0.56.2 because that tag does not build in
      # the sandbox. So ask whether the newest tag is ahead of US, rather than
      # whether we happen to be sitting on one.
      newest=$(latest_tag "$repo")
      if [ -z "$newest" ]; then
        # Not necessarily a problem: sops-nix has exactly one tag, called
        # `assets`, which is why flake.nix pins it by rev in the first place.
        # Tell those apart from a GitHub that is not answering.
        if gh api "repos/$repo/tags" --jq length >/dev/null 2>&1; then
          rev_verdict "$name" "$repo" "$at" "$age" "$modified" "upstream publishes no version tags"
        else
          finding "$name" "${at:0:9} (${age}d)" "?" "cannot reach GitHub"
        fi
      else
        # `status`, not `ahead_by` alone (#1006). ahead_by == 0 has TWO
        # meanings and only one is a finding: the pin is behind the tag, or the
        # pin IS the tag. Reading ahead_by alone put both in the else, so a pin
        # sitting exactly on the newest release was reported as missing it --
        # forever, since no bump can make ahead_by positive. Three rows of the
        # 2026-09-26 review were that, two of them pins bumped the day before
        # BECAUSE this review asked. A review that manufactures work stops
        # being read.
        #
        # GitHub answers it directly: identical / ahead / behind / diverged.
        # That also matches what the comment above says this is for -- whether
        # the newest tag is ahead of US -- which `identical` answers no to.
        # `|| cmp=""` because this script runs under errexit (writeShellApplication
        # sets it), so a failing substitution ENDS the review rather than taking
        # the branch written for it -- the "not comparable" arm below was dead
        # code. A pin whose sha the repo no longer has (a force-push, a fork,
        # a collected commit) is a 404, and the whole table stopped there with
        # no message. tests/CLAUDE.md has the general form.
        cmp=$(gh api "repos/$repo/compare/$newest...$at" \
          --jq '"\(.status) \(.ahead_by) \(.behind_by)"' 2>/dev/null) || cmp=""
        read -r cmp_status cmp_ahead cmp_behind <<<"$cmp" || true
        case "$cmp_status" in
          "")
            ok "$name" "${at:0:9} (${age}d)" "$newest, not comparable"
            ;;
          identical)
            # Ours can gain a commit past its newest tag, which the daily job moves to.
            if ours "$repo"; then
              rev_verdict "$name" "$repo" "$at" "$age" "$modified" "at $newest"
            else
              ok "$name" "${at:0:9} (${age}d)" "at $newest"
            fi
            ;;
          ahead)
            rev_verdict "$name" "$repo" "$at" "$age" "$modified" "$cmp_ahead commits past $newest"
            ;;
          *)
            finding "$name" "${at:0:9} (${age}d)" "$newest" \
              "upstream tagged a release this pin does not have ($cmp_behind commits behind)"
            ;;
        esac
      fi
      ;;
    tag)
      newest=$(latest_tag "$repo")
      if [ -z "$newest" ]; then
        ok "$name" "$at" "tag list unreadable"
      elif [ "$newest" = "$at" ]; then
        ok "$name" "$at" "newest"
      else
        finding "$name" "$at" "$newest" "newer tag available"
      fi
      ;;
    ref)
      # A branch that has not moved in four months is either a very quiet
      # project or a ref that no longer means what it says.
      #
      # But not every "ref" is a branch, and disko's `latest` is the example
      # this comment used to hold up. It is an ANNOTATED TAG that upstream
      # re-points at each release; flake-pins.py classifies by shape -- a bare
      # name is a ref, `vN.N.N` is a tag -- so it lands here. Age is then taken
      # from OUR lock, which measured our pin's date and blamed it for
      # upstream's release cadence: on 2026-09-10 this read "232 days" while
      # `latest` dereferenced to v1.13.0, the newest tag disko has. There was
      # nothing to update, and it was a finding on every run.
      #
      # So ask the question the shape hides. A ref that resolves to the newest
      # tag's commit is current no matter how long ago that release was cut --
      # `gh api commits/<ref>` dereferences an annotated tag for us.
      if [ "$at" != "(default)" ] && [ "$age" -gt 120 ]; then
        newest=$(latest_tag "$repo")
        ref_commit=$(gh api "repos/$repo/commits/$at" --jq .sha 2>/dev/null)
        newest_commit=""
        [ -n "$newest" ] &&
          newest_commit=$(gh api "repos/$repo/commits/$newest" --jq .sha 2>/dev/null)
        if [ -n "$ref_commit" ] && [ "$ref_commit" = "$newest_commit" ]; then
          ok "$name" "$at (${age}d)" "$newest, the newest tag"
        else
          finding "$name" "$at, ${age}d" "-" \
            "a ref chosen on purpose that has not moved in $age days"
        fi
      elif [ "$at" = "(default)" ] && ours "$repo"; then
        # Ours, following its default branch: the locked commit is the pin (#2395).
        at=$(jq -r --arg n "$name" '.nodes[.nodes.root.inputs[$n]].locked.rev' flake.lock)
        rev_verdict "$name" "$repo" "$at" "$age" "$modified"
      else
        ok "$name" "$at" "${age}d old"
      fi
      ;;
  esac
done <<<"$inputs"

# ---------------------------------------------------------------- CI health --

echo "${bold}Asking what CI did${off}" >&2

# Every scheduled workflow, and how long it may go without a run before its
# silence is itself the finding. review.yml is not in this list: a job that
# reports on its own last run has nothing to say on the night it is the thing
# that broke.
# $4 limits to one branch: a PR run of arm64.yml must not hide a red or
# missing run on main. The watchdog's fallback dispatch runs on main, so it counts.
ci() {
  local line branch=()
  [ -n "${4:-}" ] && branch=(--branch "$4")
  line=$(gh run list --workflow "$1" "${branch[@]}" --limit 1 \
    --json conclusion,createdAt --jq '.[0] // empty | "\(.conclusion)\t\(.createdAt)"' \
    2>/dev/null)
  ci_row "$1" "$2" "${3:-finding}" "$line" "$(date +%s)"
}

while read -r wf hours none branch; do
  ci "$wf" "$hours" "$none" "$branch"
done <<<"$ci_workflows"

# A nixpkgs bump that broke something is held as a draft PR; a held bump that
# nobody has dealt with in three days is a finding. created_at is when the
# stall began: failed nights update the PR rather than recreate it.
pr_line="" pr_err=0
pr_line=$(gh api "repos/{owner}/{repo}/pulls?head={owner}:update/nixpkgs-blocked&state=open" \
  --jq '.[0] // empty | "\(.number)\t\(.created_at)"' 2>/dev/null) || pr_err=1
blocked_row "${pr_line%%$'\t'*}" "${pr_line#*$'\t'}" "$(date +%s)" "$pr_err"
# Tag-triggered, so no runs is not a disabled workflow. GitHub kept none for it
# the day after it published v4.0.3-2 (#690).
ci release.yml 8760 ok

# main's commits, newest first, against every install-check run on each. Walked
# by commit rather than by run, because a commit that started no run at all --
# a merge pushed by GITHUB_TOKEN, #671 -- is the case a run list cannot show.
main_install_runs() {
  local commits runs sha id status jobs
  commits=$(gh api "repos/{owner}/{repo}/commits?sha=main&per_page=30" --jq '.[].sha') || return 1
  runs=$(gh run list --workflow install-check.yml --branch main --limit 100 \
    --json databaseId,headSha,status --jq '.[] | "\(.headSha)\t\(.databaseId)\t\(.status)"') || return 1
  for sha in $commits; do
    if ! grep -q "^$sha	" <<<"$runs"; then
      printf '%s\t-\t-\t-\n' "$sha"
      continue
    fi
    grep "^$sha	" <<<"$runs" | while IFS=$'\t' read -r _ id status; do
      # shellcheck disable=SC2016  # jq, not shell: nothing in it expands
      jobs=$(gh api "repos/{owner}/{repo}/actions/runs/$id/jobs" --jq '
        [.jobs[] | select(.name == "install")][0] as $j
        | [ ($j.steps // [])[] | select(.name == "Nothing here can affect an install") ][0].conclusion as $g
        | "\($g // "null")\t\($j.conclusion // "null")"') || {
        printf '%s\terror\terror\terror\n' "$sha"
        continue
      }
      printf '%s\t%s\t%s\n' "$sha" "$status" "$jobs"
    done
  done
}

if ! install_runs=$(main_install_runs); then
  finding "main install" "-" "could not read" "gh could not list main's commits or install runs"
else
  IFS=$'\t' read -r verdict vsha vdetail <<<"$(main_install_verdict <<<"$install_runs")"
  case "$verdict" in
    verified)
      if [ "$vdetail" -gt 0 ]; then
        ok "main install" "${vsha:0:7}" "installed, success ($vdetail newer commit(s) cannot affect an install)"
      else
        ok "main install" "${vsha:0:7}" "installed, success"
      fi
      ;;
    unreadable) finding "main install" "${vsha:0:7}" "could not read" "gh could not read install-check jobs" ;;
    running) ok "main install" "${vsha:0:7}" "still running" ;;
    none) finding "main install" "${vsha:0:7}" "no install check ran" "gh workflow run install-check.yml --ref main" ;;
    unverified) finding "main install" "${vsha:0:7}" "never installed: $vdetail" "gh workflow run install-check.yml --ref main" ;;
    *) finding "main install" "-" "no install-affecting commit in the last 30" "read install-check.yml's runs on main" ;;
  esac
fi

# -------------------------------------------------------------------- print --

when=$(date -u +%F)
table="| what | have | upstream | |"$'\n'"|---|---|---|---|"$'\n'"$rows"

echo
if [ "$findings" -eq 0 ]; then
  echo "${green}${bold}All green${off} -- nothing pinned is behind and every job ran and passed."
else
  echo "${yellow}${bold}$findings thing(s) need attention${off}"
fi
echo
echo "$table" | sed "s/\*\*/${red}/;s/\*\*/${off}/"
echo "${dim}$when${off}"

[ "$mode" = report ] || exit 0

# ------------------------------------------------------------------- report --

# One issue, edited in place, closed when the table is clean. A check broken
# for a week should read as one problem, not seven -- the same reasoning
# nightly.yml's reporter states, and the same find-or-create shape.
title="Nightly review: what needs updating and fixing"
# The run that wrote this, when there is one. Run from a prompt there is not,
# and half a URL is worse than none.
if [ -n "${GITHUB_RUN_ID:-}" ]; then
  run="${GITHUB_SERVER_URL:-https://github.com}/${GITHUB_REPOSITORY}/actions/runs/${GITHUB_RUN_ID}"
else
  run="(run by hand)"
fi

existing=$(gh issue list --state open --search "\"$title\" in:title" \
  --json number --jq '.[0].number // empty' 2>/dev/null)

if [ "$findings" -eq 0 ]; then
  if [ -n "$existing" ]; then
    gh issue close "$existing" --comment "All green as of $when. $run"
    echo "closed #$existing"
  else
    echo "nothing to report"
  fi
  exit 0
fi

body="Reviewed $when. $run

$table

Edited in place each night by \`review.yml\`, and closed automatically when
everything is green. Run it yourself with \`nix run .#review\`."

# A milestone on both paths, because the board row above flags any open issue
# without one -- this one included, so it could never close itself (#670).
milestone="Keeping the lights on"
if [ -n "$existing" ]; then
  gh issue edit "$existing" --milestone "$milestone" --body "$body"
  echo "updated #$existing"
else
  gh issue create --title "$title" --label dependencies --milestone "$milestone" --body "$body"
fi
