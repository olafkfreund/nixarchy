#!/usr/bin/env bash
# Is p620 free of the OTHER workflow's VM job? (#1365) Needs gh and jq; $GH is stubbable.
# Prints "free" (exit 0), "busy: <workflow> run <id> job <name>" (exit 1), exit 2 if unknown.
# install asks about omarchy-edge's `verify`; edge asks about install-check's `install`.
# An install still in its wait step does not count for edge (#1524), so the two cannot wait on each other.
# image asks about nightly, edge verify and PR installs. image-build
# also takes an exclusive host lock against the shared locks on those builds.
set -euo pipefail
case ${1:-} in
  shared|image-build)
    mode=$1; shift
    # The Nix build directory is the same inode in all p620 runner units.
    build_dir=$(nix config show build-dir)
    exec 9<"${build_dir:?Nix build-dir is empty}"
    flock=${VM_HOST_FLOCK:-/run/current-system/sw/bin/flock}
    if [[ $mode == shared ]]; then
      "$flock" --shared --timeout 16260 9 || {
        rc=$?
        echo "::error::could not acquire shared VM host lock (flock exit $rc)" >&2
        exit "$rc"
      }
      exec "$@"
    fi
    deadline=$((SECONDS + 10800))
    while :; do
      if reason=$(bash "$0" image 2>&1); then
        if "$flock" --exclusive --nonblock --conflict-exit-code 200 9; then
          echo "$reason"
          exec timeout --kill-after 30s 270m "$@"
        else
          rc=$?
          if (( rc != 200 )); then
            echo "::error::could not acquire exclusive VM host lock (flock exit $rc)" >&2
            exit "$rc"
          fi
        fi
        reason="another VM job holds the host lock"
      fi
      if (( SECONDS >= deadline )); then
        echo "::error::gave up after 3 hours waiting for the VM host: $reason"
        exit 1
      fi
      echo "Waiting for the VM host: $reason"
      sleep 60
    done
    ;;
esac
case ${1:-} in
  install) wf=omarchy-edge.yml job=verify wait="" ;;
  edge) wf=install-check.yml job=install wait="Wait for edge's VM checks to leave this host" ;;
  image) wf=omarchy-edge.yml job=verify wait="" ;;
  *) echo "usage: vm-host-free.sh <install|edge|image|shared command...|image-build command...>" >&2; exit 2 ;;
esac
repo=${GITHUB_REPOSITORY:?}
unknown() { echo "::warning::vm-host-free: $1; not known to be free" >&2; exit 2; }
# Capture first: a process substitution would hide a failed call and read as free (CLAUDE.md §4).
runs=$(${GH:-gh} api "repos/$repo/actions/runs?status=in_progress&per_page=50") || unknown "run list failed"
jq -e '.workflow_runs | type == "array"' >/dev/null <<<"$runs" || unknown "run list unreadable"
if [[ $1 == image ]]; then
  # Keep clear of the gaps between the two nightly install chains' jobs.
  nightly=$(jq -r '[.workflow_runs[] | select(.path == ".github/workflows/nightly.yml")] | first | .id // empty' <<<"$runs") ||
    unknown "nightly run list unreadable"
  [ -z "$nightly" ] || { echo "busy: nightly.yml run $nightly"; exit 1; }
fi
check_jobs() {
  local workflow=$1 job_name=$2 wait_step=$3 ids id jobs hit
  ids=$(jq -r --arg p ".github/workflows/$workflow" --arg me "${GITHUB_RUN_ID:-}" \
    '.workflow_runs[] | select(.path == $p and (.id|tostring) != $me) | .id' <<<"$runs") || unknown "run list unreadable"
  for id in $ids; do
    jobs=$(${GH:-gh} api "repos/$repo/actions/runs/$id/jobs") || unknown "job list for run $id failed"
    hit=$(jq -r --arg j "$job_name" --arg w "$wait_step" '.jobs[] | select(.name == $j and .status == "in_progress"
      and ([.steps[]? | select(.name == $w and .status == "in_progress")] | length) == 0) | .name' <<<"$jobs") ||
      unknown "job list for run $id unreadable"
    [ -z "$hit" ] || { echo "busy: $workflow run $id job $hit"; exit 1; }
  done
}
check_jobs "$wf" "$job" "$wait"
if [[ $1 == image ]]; then
  check_jobs install-check.yml install ""
fi
echo free
