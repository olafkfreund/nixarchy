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

    # The workflow runs this script, and the old README-only branch is gone.
    grep -qF '.github/scripts/edge-merge-main.sh origin/main' "$workflow" \
      || fail "omarchy-edge.yml does not call edge-merge-main.sh"
    ! grep -qF 'git show :2:README.md' "$workflow" \
      || fail "omarchy-edge.yml still carries the README-only merge branch"

    echo "merge-counts: 5 cases hold"
    touch $out
  ''
