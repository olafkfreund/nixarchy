{ pkgs }:
# Edge's merge of main resolves a conflict only when it differs in derived
# counts, and refuses prose, versions and files readme-counts.sh does not
# write (#2299). Every case runs edge-merge-main.sh, the code the workflow runs,
# against a real `git merge` in a throwaway repository.
pkgs.runCommand "nixarchy-merge-counts"
  {
    nativeBuildInputs = [
      pkgs.git
      pkgs.python3
      pkgs.gnused
      pkgs.gnugrep
      pkgs.diffutils
      pkgs.yq-go
    ];
    mergeCounts = ../.github/scripts/merge-counts.py;
    edgeMerge = ../.github/scripts/edge-merge-main.sh;
    workflow = ../.github/workflows/omarchy-edge.yml;
  }
  ''
    set -euo pipefail
    # Hermetic: no caller config, no caller identity (AGENTS.md §4).
    export HOME=$TMPDIR GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
    export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
    mkdir "$TMPDIR/s"
    cp "$edgeMerge" "$TMPDIR/s/edge-merge-main.sh"
    cp "$mergeCounts" "$TMPDIR/s/merge-counts.py"

    fail() {
      echo "merge-counts: $*" >&2
      exit 1
    }
    fresh() {
      rm -rf "$TMPDIR/r"
      mkdir -p "$TMPDIR/r/.github/scripts" "$TMPDIR/r/docs"
      cd "$TMPDIR/r"
      git init -q -b edge
      printf '%s\n' 'readme="$root/docs/a.md"' 'readme="$root/README.md"' 'word_for() {' \
        '  case "$1" in' '    1) echo One ;; 12) echo Twelve ;; 21) echo Twenty-one ;;' '  esac' '}' \
        >.github/scripts/readme-counts.sh
      printf '%s\n' 'Intro line.' "" 'It ships 700 commands and Twelve skills.' "" 'Middle.' "" 'Tail line.' >docs/a.md
      printf '%s\n' 'Install with nixos-26.05 today.' 'There are 40 apps.' "" 'Spacer.' >README.md
      printf '%s\n' 'Count 3.' >other.md
      printf '%s\n' '{' '  inputs.omarchy.url = "github:basecamp/omarchy/aaaa";' '  omarchyVersion = "1.0";' '}' >flake.nix
      printf '%s\n' '{"omarchy": "aaaa"}' >flake.lock
      git add -A
      git commit -qm base
      git branch main
    }
    # side <branch> <sed expression> <file>
    side() {
      git checkout -q "$1"
      sed -i "$2" "$3"
      git commit -qam "$1"
      git checkout -q edge
    }
    run() {
      rc=0
      res=$(bash "$TMPDIR/s/edge-merge-main.sh" main 2>"$TMPDIR/err") || rc=$?
    }
    refused() { # case path pattern
      [ "$rc" = 1 ] || fail "$1: expected a refusal, got exit $rc"
      [ "$res" = "$2" ] || fail "$1: expected unresolved '$2', got '$res'"
      grep -qF "$3" "$TMPDIR/err" || fail "$1: no '$3' in: $(cat "$TMPDIR/err")"
      ! git rev-parse -q --verify HEAD^2 >/dev/null || fail "$1: a merge was committed"
    }

    # 1. A count-only conflict, and a non-conflicting edit from main in the same file.
    fresh
    side main 's/700/705/; s/Tail line\./Tail line, edited on main./' docs/a.md
    side edge 's/700 commands and Twelve/735 commands and Twenty-one/' docs/a.md
    run
    [ "$rc" = 0 ] || fail "count-only: exit $rc: $(cat "$TMPDIR/err")"
    git rev-parse -q --verify HEAD^2 >/dev/null || fail "count-only: no merge commit"
    printf '%s\n' 'Intro line.' "" 'It ships 735 commands and Twenty-one skills.' "" 'Middle.' "" \
      'Tail line, edited on main.' >"$TMPDIR/want"
    cmp "$TMPDIR/want" docs/a.md || fail "count-only: resolved file is not edge's count plus main's edit: $(cat docs/a.md)"

    # 2. Prose: refused, nothing committed.
    fresh
    side main 's/Middle\./Middle, reworded on main./' docs/a.md
    side edge 's/Middle\./Middle, reworded on edge./' docs/a.md
    run
    refused prose docs/a.md "not only a count: Middle, reworded on edge."

    # 3. A file readme-counts.sh does not write: refused, left as git left it.
    fresh
    side main 's/3/4/' other.md
    side edge 's/3/5/' other.md
    run
    refused outside other.md "not a file readme-counts.sh writes: other.md"
    grep -q '^<<<<<<<' other.md || fail "outside: other.md was touched"

    # 4. README prose: refused (owner, 2026-12-16).
    fresh
    side main 's/Spacer\./Spacer from main./' README.md
    side edge 's/Spacer\./Spacer from edge./' README.md
    run
    refused readme-prose README.md "not only a count: Spacer from edge."

    # 5. A channel version beside a count in one conflict: refused on the version.
    fresh
    side main 's/26\.05/26.11/; s/40 apps/41 apps/' README.md
    side edge 's/40 apps/45 apps/' README.md
    run
    refused readme-version README.md "not only a count: Install with nixos-26.05 today."

    # 6. A literal that is not a count (`N`) against a count: refused (#2299 review F3).
    fresh
    side main 's/Middle\./Press N to go./' docs/a.md
    side edge 's/Middle\./Press 3 to go./' docs/a.md
    run
    refused literal docs/a.md "not only a count: Press 3 to go."

    # 7. git merge-file killed by a signal: refused, not an empty file committed (F2).
    mkdir -p "$TMPDIR/killgit"
    printf '%s\n' '#!${pkgs.runtimeShell}' '[ "$1" != merge-file ] || kill -9 $$' 'exec ${pkgs.git}/bin/git "$@"' \
      >"$TMPDIR/killgit/git"
    chmod +x "$TMPDIR/killgit/git"
    fresh
    side main 's/700/705/' docs/a.md
    side edge 's/700/735/' docs/a.md
    PATH=$TMPDIR/killgit:$PATH run
    refused signal docs/a.md "git merge-file failed on docs/a.md"

    # 8. The workflow's own bootstrap, on an edge that predates the helpers (F1): the
    # helpers come from GITHUB_SHA, not from the edge checkout.
    fresh
    git checkout -q -b wf main
    mkdir -p .github/scripts
    cp "$TMPDIR/s/edge-merge-main.sh" "$TMPDIR/s/merge-counts.py" .github/scripts/
    git add .github/scripts
    git commit -qm wf
    git checkout -q edge
    side main 's/700/705/' docs/a.md
    side edge 's/700/735/' docs/a.md
    [ ! -e .github/scripts/edge-merge-main.sh ] || fail "bootstrap: the edge fixture already has the helper"
    sed -n '/^ *helper="\$RUNNER_TEMP\/merge-helper"$/,/^ *done$/p' "$workflow" | sed 's/^ *//' >"$TMPDIR/bootstrap.sh"
    [ "$(wc -l <"$TMPDIR/bootstrap.sh")" -ge 4 ] || fail "omarchy-edge.yml has no helper bootstrap from GITHUB_SHA"
    grep -qF 'bash "$helper/edge-merge-main.sh" origin/main' "$workflow" \
      || fail "omarchy-edge.yml does not run the bootstrapped edge-merge-main.sh"
    ! grep -qF '$(.github/scripts/edge-merge-main.sh' "$workflow" \
      || fail "omarchy-edge.yml runs edge-merge-main.sh from the edge checkout"
    (
      GITHUB_SHA=$(git rev-parse wf)
      RUNNER_TEMP=$TMPDIR/rt
      fail() { echo "bootstrap: $*" >&2; exit 1; }
      . "$TMPDIR/bootstrap.sh"
      bash "$helper/edge-merge-main.sh" main >/dev/null
    ) || fail "bootstrap: the workflow's helpers did not merge an edge that predates them"
    git rev-parse -q --verify HEAD^2 >/dev/null || fail "bootstrap: no merge commit"
    ! grep -qF 'git show :2:README.md' "$workflow" \
      || fail "omarchy-edge.yml still carries the README-only merge branch"

    # 9. The workflow's whole "Merge main" step (unpin, bootstrap, merge, report),
    # on an edge that lacks main and carries its own Omarchy pin.
    step=$TMPDIR/merge-step.sh
    yq -r '.jobs.prepare.steps[] | select(.id == "merge") | .run' "$workflow" >"$step" \
      || fail "merge-step: yq could not read omarchy-edge.yml"
    [ -s "$step" ] || fail "merge-step: omarchy-edge.yml has no prepare step with id merge"
    merge_step() { # <sed for main> <sed for edge>, both on docs/a.md
      fresh
      git checkout -q -b wf main
      mkdir -p .github/scripts
      cp "$TMPDIR/s/edge-merge-main.sh" "$TMPDIR/s/merge-counts.py" .github/scripts/
      git add .github/scripts
      git commit -qm wf
      git checkout -q edge
      sed -i 's|omarchy/aaaa|omarchy/bbbb|; s|"1.0"|"2.0"|' flake.nix
      printf '%s\n' '{"omarchy": "bbbb"}' >flake.lock
      git commit -qam repin
      side main "$1" docs/a.md
      side edge "$2" docs/a.md
      git update-ref refs/remotes/origin/main main
      gho=$TMPDIR/gho
      : >"$gho"
      rc=0
      (
        export MAIN_IN=false GITHUB_OUTPUT=$gho
        GITHUB_SHA=$(git rev-parse wf) || exit 3
        RUNNER_TEMP=$(mktemp -d) || exit 3
        export GITHUB_SHA RUNNER_TEMP
        # Actions runs a step with no shell: key as bash -e.
        bash -e "$step"
      ) >"$TMPDIR/err" 2>&1 || rc=$?
    }
    merge_step 's/700/705/' 's/700/735/'
    [ "$rc" = 0 ] || fail "merge-step count: exit $rc: $(cat "$TMPDIR/err")"
    [ "$(git rev-parse HEAD^2)" = "$(git rev-parse main)" ] || fail "merge-step count: HEAD^2 is not origin/main"
    merged=$(git show HEAD:docs/a.md) || fail "merge-step count: no docs/a.md in the merge commit"
    [[ $merged == *'It ships 735 commands'* ]] || fail "merge-step count: the merge commit lost edge's count: $merged"
    git diff --quiet main HEAD -- flake.nix flake.lock \
      || fail "merge-step count: the merge commit kept edge's pin, not the base's: $(git diff main HEAD -- flake.nix flake.lock)"
    ! grep -q '^failed=' "$gho" || fail "merge-step count: $(cat "$gho")"
    merge_step 's/Middle\./Middle, main./' 's/Middle\./Middle, edge./'
    [ "$rc" = 1 ] || fail "merge-step prose: expected exit 1, got $rc: $(cat "$TMPDIR/err")"
    grep -qx 'failed=merge-conflict: docs/a.md' "$gho" || fail "merge-step prose: GITHUB_OUTPUT is: $(cat "$gho")"

    echo "merge-counts: 9 cases hold"
    touch $out
  ''
