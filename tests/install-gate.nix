{ pkgs }:
# The gate that decides whether a pull request runs the install VM.
#
# It is worth a check because the two directions cost very differently. A false
# RUN wastes 26-46 minutes on one serialised slot. A false SKIP merges a
# broken installer with nothing having looked at it -- and that is exactly
# what #123 was: hosts/<name>/ layout changed module ORDER, which changed the
# system path hash, and the installer then tried to build 517 derivations
# offline. No file anyone would have called "installer" was touched.
#
# So the script stays a denylist, and this asserts both questions it answers:
# build.yml's "can this change anything Nix builds?" and install-check.yml's
# narrower "can this change an INSTALL?".
pkgs.runCommand "nixarchy-install-gate"
  {
    nativeBuildInputs = [
      pkgs.bash
      pkgs.coreutils
      pkgs.jq
    ];
    gate = ../.github/scripts/pr-touches-build.sh;
  }
  ''
    fails=0
    # $2 is the mode: empty for the build question, --install for the narrow
    # one. Passing the file list on stdin is the script's own test seam.
    t() {
      got=$(printf '%s\n' "$3" | bash $gate $2 - 2>/dev/null || true)
      if [ "$got" = "$4" ]; then echo "  ok      $1"
      else echo "  FAILED  $1: got '$got', wanted '$4'"; fails=$((fails + 1)); fi
    }

    echo "the install question:"
    # The saving. A check the install job does not build cannot change an
    # install, and this one cost a 37-minute VM on the day it was added.
    t "an unrelated check does not run the VM" --install "tests/substitutable.nix" false
    t "docs do not"                            --install "docs/manual/android.md" false
    # The three the job actually builds, and the two files they import. These
    # are the entries whose absence would make the saving unsafe.
    t "tests/install.nix does"                 --install "tests/install.nix" true
    t "tests/free-space.nix does"              --install "tests/free-space.nix" true
    t "tests/installer-refusal.nix does"       --install "tests/installer-refusal.nix" true
    # #1082: the helpers the install checks really import. The two names that
    # stood here named files that do not exist, and asserted that they did.
    t "the VM cleanup wrapper does"            --install "tests/with-vm-cleanup.nix" true
    t "the VM cleanup script does"             --install "tests/vm-cleanup.py" true
    # #123's lesson: relevance is not a directory name.
    t "a module does"                          --install "modules/nixos.nix" true
    t "installer code does"                    --install "installer/install.sh" true
    t "a data row does"                        --install "data/apps.nix" true
    # README does not run the VM, and the pair below is the claim: exempt
    # from the INSTALL question, still relevant to the BUILD one. The guard
    # that matters -- build.yml deriving the app and command counts from
    # data/ and grepping README for them, which caught #424 -- lives in the
    # omarchy job, which the install gate never covered.
    t "README does not run the VM"             --install "README.md" false

    # `AGENTS.md` matched at the ROOT only, so installer/AGENTS.md ran a
    # 26-46 minute VM install for a markdown file. Every depth, because
    # `case` globs cross `/` and the fix relies on that.
    t "a nested AGENTS.md does not run the VM"  --install "installer/AGENTS.md" false
    t "nor a deeper one"                        --install "a/b/AGENTS.md" false
    t "nor the root one"                        --install "AGENTS.md" false
    t "an intent does not run the VM"           --install "intent/2026-11-08-1-x.md" false
    t "nor a plan with a doc change"            --install "$(printf '%s\n' plan/2026-11-08-1-x.md spec/2026-11-08-1-x.md AGENTS.md)" false
    # checks.contribute-skill reads these, and no install can (#2194).
    t "nor the contributor skill"               --install ".agents/skills/nixarchy-contribute/testing.md" false
    t "nor its Claude Code link"                --install ".claude/skills/nixarchy-contribute" false
    t "a plan with a module still does"         --install "$(printf '%s\n' plan/2026-11-08-1-x.md modules/nixos.nix)" true

    echo "the build question, unchanged:"
    t "an unrelated check still builds"        "" "tests/substitutable.nix" true
    # The half of the README pair that keeps #424's guard honest. If this
    # ever flips to false, a README whose counts disagree with data/ merges
    # without the omarchy job ever looking at it.
    t "README still builds"                    "" "README.md" true
    t "the gate itself always does"            "" ".github/scripts/pr-touches-build.sh" true
    t "a nested AGENTS.md builds nothing"      "" "modules/AGENTS.md" false
    # The root one is what the skill cites by section, so renaming a heading
    # must run checks.contribute-skill (#2194).
    t "the root AGENTS.md builds"              "" "AGENTS.md" true
    t "the contributor skill builds"           "" ".agents/skills/nixarchy-contribute/lessons.md" true
    t "a nested AGENTS.md in a skill does not" "" ".agents/skills/example/AGENTS.md" false
    t "an artifact-only PR builds nothing"     "" "$(printf '%s\n' intent/2026-11-08-1-x.md spec/2026-11-08-1-x.md)" false
    t "install-check.yml always does"          "" ".github/workflows/install-check.yml" true

    # This line used to read `t "docs still do not" "" "docs/…" false`, and it
    # was asserting the ARRANGEMENT rather than the property -- it made a real
    # hole look deliberate. Eight derivations take `docs/` or
    # `.github/scripts/` as INPUTS, so both provably CAN change a derivation,
    # which is the one thing the denylist promises its entries cannot do.
    #
    # A pull request editing only `omarchy-config-delta.sh` answered `false`,
    # so `checks.config-delta` -- the check whose entire job is testing that
    # script -- never ran on it. Same shape for package-delta, patched-files,
    # release-notes, bin-ledger, swap-guard and doc-options.
    #
    # `doc-options` reads `${../docs}` WHOLESALE, so this cannot be narrowed
    # to the doc files named in a grep: any page can move that output.
    echo "derivation inputs are not deniable (the build question):"
    t "a delta script builds"                  "" ".github/scripts/omarchy-config-delta.sh" true
    t "so does the package delta"              "" ".github/scripts/omarchy-package-delta.sh" true
    t "so does the patched-files script"       "" ".github/scripts/omarchy-patched-files.sh" true
    t "so do the release notes"                "" ".github/scripts/release-notes.sh" true
    t "so does the ledger checker"             "" ".github/scripts/check-bin-ledger.py" true
    t "a manual page builds (doc-options)"     "" "docs/manual/android.md" true
    t "so does the troubleshooting page"       "" "docs/manual/troubleshooting.md" true
    # A workflow file still cannot change a derivation, so the rest of
    # `.github/` stays denied -- narrowing this arm must not widen that one.
    t "an unrelated workflow still does not"   "" ".github/workflows/release.yml" false

    echo "and none of them runs the install VM:"
    # The expensive saving is the one that must survive this change: the three
    # checks the install job builds import only ./hardware-configuration.nix
    # and ./test-instrumentation.nix, so none of these can reach an install.
    t "a delta script does not"                --install ".github/scripts/omarchy-config-delta.sh" false
    t "the troubleshooting page does not"      --install "docs/manual/troubleshooting.md" false

    # #554 gave a push to main its own diff for the INSTALL question, so a
    # docs-only merge stops spending 55 minutes of the one VM slot. Every way
    # that can fail must fall back to running everything, and these are the
    # paths that need no network to assert -- the API path itself is tested
    # against real commits in the pull request, because a sandboxed
    # derivation has neither a token nor a network.
    #
    # If one of these ever answers `false`, main stops installing and nothing
    # says so.
    echo "a push whose diff cannot be established runs everything:"
    pushq() {
      got=$(EVENT_NAME=push GH_REPO=o/r GITHUB_SHA=deadbeef GITHUB_EVENT_PATH=$2 \
        bash $gate --install 2>/dev/null || true)
      if [ "$got" = true ]; then echo "  ok      $1"
      else echo "  FAILED  $1: got '$got', wanted 'true'"; fails=$((fails + 1)); fi
    }
    printf '{"before":"0000000000000000000000000000000000000000"}' > zeroed.json
    printf '{}' > nobefore.json
    pushq "a zeroed before (new branch, force push)" zeroed.json
    pushq "an event payload without .before"        nobefore.json
    pushq "no event payload at all"                 /nonexistent-event.json
    # The build question on main is never filtered: two pull requests green
    # apart can break main together, and main's build is what catches it.
    got=$(EVENT_NAME=push bash $gate 2>/dev/null || true)
    if [ "$got" = true ]; then echo "  ok      the build question on a push is never filtered"
    else echo "  FAILED  build question on push: got '$got', wanted 'true'"; fails=$((fails + 1)); fi

    echo "a rename counts its old path (#2170):"
    # The gh paths, not the stdin seam: the stub applies the script's own --jq
    # to a fixture, so this tests the expression the script really sends.
    mkdir -p stubs
    printf '%s\n' '#!${pkgs.bash}/bin/bash' \
      'while [ "$1" != --jq ]; do shift || exit 2; done' \
      'exec jq -r "$2" "$FIX"' > stubs/gh
    chmod +x stubs/gh
    rename='{"filename":"docs/moved.md","previous_filename":"modules/nixos.nix"}'
    printf '[%s]\n' "$rename" > pr.json
    printf '{"files":[%s]}\n' "$rename" > push.json
    printf '{"before":"%s"}\n' 1111111111111111111111111111111111111111 > event.json
    got=$(PATH=$PWD/stubs:$PATH FIX=pr.json EVENT_NAME=pull_request GH_REPO=o/r PR_NUMBER=1 \
      bash $gate --install 2>/dev/null || true)
    if [ "$got" = true ]; then echo "  ok      a PR moving a module into docs/ runs the VM"
    else echo "  FAILED  PR rename: got '$got', wanted 'true'"; fails=$((fails + 1)); fi
    got=$(PATH=$PWD/stubs:$PATH FIX=push.json EVENT_NAME=push GH_REPO=o/r GITHUB_SHA=2222 \
      GITHUB_EVENT_PATH=$PWD/event.json bash $gate --install 2>/dev/null || true)
    if [ "$got" = true ]; then echo "  ok      a push moving a module into docs/ runs the VM"
    else echo "  FAILED  push rename: got '$got', wanted 'true'"; fails=$((fails + 1)); fi
    # Control: the stub really answers, so a docs-only rename still skips.
    printf '[{"filename":"docs/b.md","previous_filename":"docs/a.md"}]\n' > pr.json
    got=$(PATH=$PWD/stubs:$PATH FIX=pr.json EVENT_NAME=pull_request GH_REPO=o/r PR_NUMBER=1 \
      bash $gate --install 2>/dev/null || true)
    if [ "$got" = false ]; then echo "  ok      a rename inside docs/ does not"
    else echo "  FAILED  docs rename: got '$got', wanted 'false'"; fails=$((fails + 1)); fi
    # The push path too: its fail-safe answers true, so only a false proves its query.
    printf '{"files":[{"filename":"docs/b.md","previous_filename":"docs/a.md"}]}\n' > push.json
    got=$(PATH=$PWD/stubs:$PATH FIX=push.json EVENT_NAME=push GH_REPO=o/r GITHUB_SHA=2222 \
      GITHUB_EVENT_PATH=$PWD/event.json bash $gate --install 2>/dev/null || true)
    if [ "$got" = false ]; then echo "  ok      a pushed rename inside docs/ does not"
    else echo "  FAILED  pushed docs rename: got '$got', wanted 'false'"; fails=$((fails + 1)); fi

    echo "fails safe:"
    # An empty list means the question could not be answered -- a paginated API
    # call that returned nothing, a renamed field. Unknown must mean run
    # everything, because the cheap answer skips every build.
    t "an empty file list runs everything"     --install "" true

    [ "$fails" -eq 0 ] || { echo "$fails failed"; exit 1; }
    echo "all ok"
    touch $out
  ''
