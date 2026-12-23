{ pkgs, ... }:
# The half of `nix run .#review` that can be checked without a network.
#
# review.sh answers "is anything we pin behind upstream", and the way it rots
# is not the comparison -- it is the reading. Someone restructures a
# `version = "x"` line, or renames a file under pkgs/apps, and every probe for
# that package quietly reports nothing at all. A watcher that has stopped
# seeing one of its subjects looks exactly like a watcher with nothing to
# report, which is the failure mode this whole change exists to end.
#
# So this asserts on --list-pins: no network, no gh, no GitHub. Every pin the
# script claims to watch must still be findable, and must still yield a
# version that looks like one.
let
  # The pins review.sh is expected to see. Hardcoded here rather than derived
  # from the script, because a list derived from the thing it checks agrees
  # with it by construction and proves nothing.
  expected = [
    "once"
    "hey-cli"
    "omacalc"
    "omacut"
    "omawrite"
    "omasnap"
    "owe"
    "folio"
    "omaview"
    "plain"
    "aether"
    "ttfx"
    "omarchy-speedtest"
    "omarchy-screensaver"
    "hype"
    "monologue"
    "cards"
    "checkmate"
    "omarchy-local-ai"
    "omarchy-android-control"
    "signed"
    "omarchy-hyprland-titlebars"
    "disktree"
  ];
in
pkgs.runCommand "nixarchy-review-pins"
  {
    nativeBuildInputs = with pkgs; [
      bash
      gnused
      gawk
      coreutils
      # flake-pins.py reads flake.lock; review.sh --list-pins does not need it,
      # but they are checked together.
      python3
      jq
    ];
  }
  ''
    # review.sh reads the pin files relative to the repository root, the way
    # it does when someone runs it at a prompt.
    mkdir -p pkgs
    cp -r ${../pkgs/apps} pkgs/apps

    bash ${../pkgs/review.sh} --list-pins > pins.txt || {
      echo "review.sh --list-pins failed outright" >&2
      exit 1
    }

    fail=0

    for name in ${builtins.concatStringsSep " " expected}; do
      line=$(grep -E "^$name	" pins.txt || true)
      if [ -z "$line" ]; then
        echo "review: $name is no longer in the pin list" >&2
        echo "  the script watches it, or it does not -- silence is the bug." >&2
        fail=1
        continue
      fi

      file=$(printf '%s' "$line" | cut -f2)
      version=$(printf '%s' "$line" | cut -f3)

      # A version that does not start with a digit is the shape of a failed
      # read, not of a release: an empty field, or a stray match.
      case "$version" in
        [0-9]*) ;;
        *)
          echo "review: $name ($file) yielded version '$version'" >&2
          echo "  the pin moved or its version line changed shape." >&2
          fail=1
          ;;
      esac
    done

    # Every app the daily bump updates (.#update selects on updateScript)
    # must be one the review watches; read from source, not from review.sh.
    watched=$(cut -f2 pins.txt)
    for f in pkgs/apps/*.nix; do
      grep -q updateScript "$f" || continue
      grep -qxF "$f" <<<"$watched" || {
        echo "review: $f has an updateScript (the daily bump updates it) but review.sh does not watch it" >&2
        fail=1
      }
    done

    got=$(wc -l < pins.txt)
    want=${toString (builtins.length expected)}
    if [ "$got" != "$want" ]; then
      echo "review: the pin list has $got entries, expected $want" >&2
      echo "  a pin was added or removed; update tests/review-pins.nix too." >&2
      fail=1
    fi

    if [ "$fail" -ne 0 ]; then
      echo >&2
      echo "What review.sh --list-pins actually printed:" >&2
      cat pins.txt >&2
      exit 1
    fi

    # And the flake's own pins, read out of flake.lock by the same script the
    # review uses. Its silent failure is identical in shape: a lock format it
    # no longer parses yields no rows, and no rows reads as nothing to report.
    cp ${../flake.lock} flake.lock
    python3 ${../pkgs/flake-pins.py} > pins-flake.txt || {
      echo "flake-pins.py could not read flake.lock" >&2
      exit 1
    }

    # One of each shape, because the review asks a different question of each
    # and a classifier that has collapsed to one answer is the bug.
    # One of each shape, and hyprland is named on purpose rather than as a
    # convenient example: it used to be pinned by revision IN THE URL, which
    # `nix flake update` cannot move and the nightly bump silently skipped. It
    # sat at 0.56.0 while nixpkgs reached 0.56.2 -- a pin meant to keep the
    # compositor AHEAD of nixpkgs had put it behind, and nothing said so,
    # because a watcher that reports nothing looks exactly like a watcher with
    # nothing to report.
    #
    # So `hyprland ref` is the assertion, not `hyprland rev`: if someone pins
    # it back to a commit, this fails and says why.
    # main pins Omarchy by tag, edge (omarchyVersion edge-*) by quattro commit
    # (#1278). Read from flake.nix, so main and edge carry this same line (#1477).
    [ "$(grep -cE '^ *omarchyVersion = "' ${../flake.nix})" = 1 ] || {
      echo "review: flake.nix has no single omarchyVersion line to read" >&2
      exit 1
    }
    omarchy_kind=tag
    if grep -qE '^ *omarchyVersion = "edge-' ${../flake.nix}; then omarchy_kind=rev; fi
    for want_line in "omarchy	$omarchy_kind" "sops-nix	rev" "zen-browser	rev" "nix-skills	rev" "nix-index-database	ref" "hyprland	ref" "nixpkgs	ref"; do
      name=''${want_line%%	*}
      kind=''${want_line##*	}
      got=$(grep -E "^$name	" pins-flake.txt | cut -f2)
      [ "$got" = "$kind" ] || {
        echo "review: flake.lock pins $name as '$got', expected '$kind'" >&2
        echo "  the review asks a different question of each shape." >&2
        cat pins-flake.txt >&2
        exit 1
      }
    done

    # The board row flags any open issue without a milestone, and the review's
    # own issue is an open issue: filed without one, it can never go green
    # (#670). A floor of two, so a renamed call is not a loop over nothing.
    filings=$(grep -E '^\s*gh issue (create|edit) ' ${../pkgs/review.sh})
    n=$(printf '%s\n' "$filings" | grep -c . || true)
    [ "$n" -ge 2 ] || {
      echo "review: expected the create and edit calls, found $n" >&2
      exit 1
    }
    if printf '%s\n' "$filings" | grep -v -- '--milestone'; then
      echo "review: the call above files the review issue without a milestone" >&2
      echo "  and the board row will then report that issue forever." >&2
      exit 1
    fi

    # The nightly files its own issue, and the same row reads it (#683).
    nightly=$(grep -E '^\s*gh issue (create|edit) ' ${../.github/workflows/nightly.yml})
    n=$(printf '%s\n' "$nightly" | grep -c . || true)
    [ "$n" -ge 2 ] || {
      echo "review: expected nightly.yml's create and edit calls, found $n" >&2
      exit 1
    }
    if printf '%s\n' "$nightly" | grep -v -- '--milestone'; then
      echo "review: nightly.yml files its issue without a milestone, and the" >&2
      echo "  board row will then report that issue until someone adds one." >&2
      exit 1
    fi

    # main's install verdict (#652), from fixture runs rather than GitHub. The
    # trap it exists for: a commit the gate judged irrelevant reports its
    # install JOB as success having installed nothing, so a verdict read off
    # the job alone calls an unverified main verified.
    verdict() { # expected, then the TSV on stdin
      local want=$1 got
      got=$(bash ${../pkgs/review.sh} --main-install-verdict | cut -f1,2)
      [ "$got" = "$want" ] || {
        echo "review: main install verdict was '$got', expected '$want'" >&2
        fail=1
      }
    }
    fail=0
    T=$(printf '\t')

    # A burst: HEAD cannot affect an install, and the commit below it that
    # can had its install evicted.
    verdict "unverified''${T}bbb" <<EOF
    aaa''${T}completed''${T}success''${T}success
    bbb''${T}completed''${T}skipped''${T}cancelled
    ccc''${T}completed''${T}skipped''${T}success
    EOF

    # Irrelevant commits above a real install: that install is the answer.
    verdict "verified''${T}ccc" <<EOF
    aaa''${T}completed''${T}success''${T}success
    bbb''${T}completed''${T}success''${T}success
    ccc''${T}completed''${T}skipped''${T}success
    EOF

    # A merge that started no run at all (#671's GITHUB_TOKEN push).
    verdict "none''${T}aaa" <<EOF
    aaa''${T}-''${T}-''${T}-
    bbb''${T}completed''${T}skipped''${T}success
    EOF

    # Evicted, then re-run by hand: the re-run counts.
    verdict "verified''${T}aaa" <<EOF
    aaa''${T}completed''${T}skipped''${T}cancelled
    aaa''${T}completed''${T}skipped''${T}success
    EOF

    # Still installing is not a finding.
    verdict "running''${T}aaa" <<EOF
    aaa''${T}in_progress''${T}skipped''${T}null
    EOF

    # Exercise the collector itself: a failed jobs request must not erase a
    # newer SHA and make an older successful install look current.
    source <(sed -n '/^main_install_runs() {/,/^}/p' ${../pkgs/review.sh})
    declare -F main_install_runs >/dev/null || {
      echo "review: could not load main_install_runs for the fixture" >&2
      exit 1
    }
    gh() {
      case "$1:$2" in
        'api:repos/{owner}/{repo}/commits?sha=main&per_page=30') printf 'aaa\nbbb\n' ;;
        'run:list')
          printf 'aaa\t101\tcompleted\n'
          [ "$GH_CASE" != mixed ] || printf 'aaa\t102\tcompleted\n'
          printf 'bbb\t201\tcompleted\n'
          ;;
        'api:repos/{owner}/{repo}/actions/runs/101/jobs') return 1 ;;
        'api:repos/{owner}/{repo}/actions/runs/102/jobs' | 'api:repos/{owner}/{repo}/actions/runs/201/jobs') printf 'skipped\tsuccess\n' ;;
        *) echo "review: unexpected gh request: $*" >&2; return 1 ;;
      esac
    }
    GH_CASE=failed
    collected=$(main_install_runs)
    if [[ "$collected" != *"aaa''${T}error''${T}error''${T}error"* ]]; then
      echo "review: failed jobs request lost newer aaa row" >&2
      fail=1
    fi
    verdict "unreadable''${T}aaa" <<<"$collected"
    GH_CASE=mixed
    collected=$(main_install_runs)
    verdict "verified''${T}aaa" <<<"$collected"

    # Exercise the production app row while keeping requests offline.
    source <(sed -n '
      /^pinned_version() {/,/^}/p
      /^latest_tag() {/,/^}/p
      /^row() {/p
      /^ok() {/p
      /^finding() {/,/^}/p
      /^app_row() {/,/^}/p
      /^compare_tsv() {/,/^}/p
      /^ours() {/,/^}/p
      /^rev_row() {/,/^}/p
      /^rev_verdict() {/,/^}/p
    ' ${../pkgs/review.sh})
    for fn in pinned_version latest_tag row ok finding app_row compare_tsv ours rev_row rev_verdict; do
      declare -F "$fn" >/dev/null || {
        echo "review: could not load $fn for the app row fixture" >&2
        exit 1
      }
    done

    app_fixture=$(mktemp -d)
    mkdir -p "$app_fixture/pkgs/apps"
    printf '%s\n' 'version = "0.20.4";' > "$app_fixture/pkgs/apps/omarchy-local-ai.nix"

    app_row_case() (
      set -euo pipefail
      local label=$1 release_tag=$2 upstream=$3 verdict=$4 count=$5
      local tags_json=''${6-} compare_refs=''${7-} comparison=''${8-}
      local name=omarchy-local-ai file=pkgs/apps/omarchy-local-ai.nix repo=omacom/omarchy-local-ai
      local release_path="repos/$repo/releases/latest" tags_path="repos/$repo/tags"
      local compare_path="repos/$repo/compare/$compare_refs" expected_requests actual_requests
      local rows="" findings=0
      cd "$app_fixture"
      # gh runs in command substitutions, so keep the trace outside their shells.
      : > requests
      expected_requests="api $release_path"
      if [ -n "$tags_json" ]; then
        expected_requests+=$'\n'"api $tags_path"
      fi
      if [ -n "$compare_refs" ]; then
        expected_requests+=$'\n'"api $compare_path"
      fi

      gh() {
        local body
        if [[ ''${1-} != api || ( $# != 2 && ( $# != 4 || ''${3-} != --jq ) ) ]]; then
          printf 'unexpected gh arguments: %s\n' "$*" >> requests
          return 1
        fi
        printf 'api %s\n' "$2" >> requests
        case "$2" in
          "$release_path")
            if [ "$release_tag" = 404 ]; then
              printf '%s\n' '{"message":"Not Found"}'
              return 1
            fi
            body="{\"tag_name\":\"$release_tag\"}"
            ;;
          "$tags_path") body=$tags_json ;;
          "$compare_path")
            case "$comparison" in
              failed) printf '%s\n' '{"message":"Not Found"}'; return 1 ;;
              unreadable) body='{"message":"No comparison status"}' ;;
              *) body="{\"status\":\"$comparison\",\"ahead_by\":2}" ;;
            esac
            ;;
          *) return 1 ;;
        esac
        if [ "$#" -eq 4 ]; then
          jq -r "$4" <<<"$body"
        else
          printf '%s\n' "$body"
        fi
      }

      app_row "$name" "$file" "$repo"
      actual_requests=$(cat requests)
      local expected_row="| $name | 0.20.4 | $upstream | $verdict |"
      if [[ "$rows" != "$expected_row"$'\n' || "$findings" != "$count" || "$actual_requests" != "$expected_requests" ]]; then
        printf 'review: app row for %s (findings=%s):\n%s  expected (findings=%s):\n%s\n' \
          "$label" "$findings" "$rows" "$count" "$expected_row" >&2
        printf '  gh requests:\n%s\n  expected requests:\n%s\n' "$actual_requests" "$expected_requests" >&2
        exit 1
      fi
    )

    app_row_case 'pin ahead' v0.20.3 '0.20.3 (pin is ahead)' ok 0 "" v0.20.3...v0.20.4 ahead
    app_row_case 'pin ahead without v' 0.20.3 '0.20.3 (pin is ahead)' ok 0 "" 0.20.3...0.20.4 ahead
    app_row_case 'exact release' v0.20.4 0.20.4 ok 0
    app_bump='**bump pkgs/apps/omarchy-local-ai.nix**'
    app_row_case 'newer release' v0.20.10 0.20.10 "$app_bump" 1
    app_row_case 'first version-shaped tag' 404 0.20.10 "$app_bump" 1 \
      '[{"name":"nightly"},{"name":"v0.20.10"},{"name":"v0.20.11"}]'
    app_row_case 'no release or version tag' 404 '?' '**cannot reach GitHub**' 1 '[{"name":"nightly"}]'
    app_indeterminate='**comparison indeterminate**'
    for comparison in failed unreadable diverged behind identical; do
      app_row_case "compare $comparison" v0.20.3 0.20.3 "$app_indeterminate" 1 "" v0.20.3...v0.20.4 "$comparison"
    done
    app_row_case 'unorderable tag' 404 0.21.0-rc1 "$app_indeterminate" 1 '[{"name":"v0.21.0-rc1"}]'
    # A branch pin has no release to compare: app_row must ask rev_verdict, or
    # it reports "cannot reach GitHub" every night and never a moved branch (#2351).
    branch_row_case() (
      set -euo pipefail
      local label=$1 compared=$2 want=$3 count=$4 rows="" findings=0
      local rev=2ba3aacf132b0e6f411165a940f21a2ba997d45a
      cd "$app_fixture"
      printf 'version = "0-unstable-2026-01-01";\nrev = "%s";\n' "$rev" > pkgs/apps/branch.nix
      gh() {
        [ "$compared" != unreachable ] || return 1
        case "$2" in
          "repos/omacom/branch/compare/$rev...HEAD") echo "$compared" ;;
          repos/omacom/branch) echo main ;;
          repos/omacom/branch/commits/main) echo headsha ;;
          "repos/omacom/branch/compare/$rev...headsha?per_page=100")
            printf '{"status":"%s","ahead_by":2,"commits":[{"commit":{"committer":{"date":"2026-01-02T00:00:00Z"}}}]}\n' "$compared"
            ;;
          *) return 1 ;;
        esac
      }
      app_row branch pkgs/apps/branch.nix omacom/branch
      # shellcheck disable=SC2053
      if [[ "$rows" != $want || "$findings" != "$count" ]]; then
        printf 'review: branch row for %s (findings=%s):\n%s' "$label" "$findings" "$rows" >&2
        exit 1
      fi
    )
    branch_row_case 'branch moved' ahead '| branch | 2ba3aacf1 (*d) | main | *2 commits behind main since 2026-01-02* |*' 1
    branch_row_case 'branch unreachable' unreachable '| branch | 0-unstable-2026-01-01 | ? | *cannot reach GitHub*' 1
    branch_row_case 'branch unmoved' identical '| branch | 2ba3aacf1 (*d) | at main | ok |*' 0
    rm -r "$app_fixture"

    # The weekly arm64 build is non-gating, so the review is the only place
    # its red shows (#2152): its scheduled runs must stay on the list.
    listed=$(bash ${../pkgs/review.sh} --list-ci) || exit 1
    case $'\n'"$listed"$'\n' in
      *$'\n'"arm64.yml 200 finding main"$'\n'*) ;;
      *)
        echo "review.sh --list-ci lost arm64.yml's row" >&2
        exit 1
        ;;
    esac
    case $'\n'"$listed"$'\n' in
      *$'\n'"nightly-vm-image.yml 30 finding main"$'\n'*) ;;
      *)
        echo "review.sh --list-ci lost nightly-vm-image.yml's row" >&2
        exit 1
        ;;
    esac

    # One workflow's row, from fixture gh output (#690). The case that broke:
    # a workflow with no runs, which a jq filter over an empty list turns into
    # "null<TAB>null" -- date refused it and the row vanished from the table.
    now=$(date -d 2026-09-14T12:00:00Z +%s)
    cirow() { # wf hours none line, then the text the row must contain
      local got
      got=$(printf '%s' "$4" | bash ${../pkgs/review.sh} --ci-row "$1" "$2" "$3" "$now" 2>&1)
      case "$got" in
        *"$5"*) ;;
        *)
          echo "review: ci row for '$4' (none=$3) was: $got" >&2
          echo "  expected it to contain: $5" >&2
          fail=1
          ;;
      esac
    }
    cirow nightly.yml 30 finding "" "| nightly.yml | - | no runs at all | **is the workflow disabled?** |"
    cirow nightly.yml 30 finding "null''${T}null" "| nightly.yml | - | no runs at all | **is the workflow disabled?** |"
    cirow release.yml 8760 ok "null''${T}null" "| release.yml | - | no runs retained | ok |"
    # A run IN FLIGHT, which is an EMPTY leading field rather than the "null"
    # the seven cases around this one assume (#1010). gh's --jq renders a null
    # conclusion as nothing at all, and tab is IFS whitespace, so the `read`
    # this file's seven original cases were written against stripped it and
    # shifted the timestamp into $conclusion -- reporting a workflow running
    # right then as disabled. None of the other cases can vary that, because
    # every one of them has a non-empty first field.
    cirow build.yml 30 finding "''${T}2026-09-14T10:00:00Z" "| build.yml | 2h ago | still running | ok |"
    cirow build.yml 30 finding "success''${T}2026-09-14T10:00:00Z" "| build.yml | 2h ago | success | ok |"
    cirow build.yml 30 finding "success''${T}2026-09-12T12:00:00Z" "| build.yml | 48h ago | last run passed | **but nothing has run for 48h** |"
    cirow build.yml 30 finding "failure''${T}2026-09-14T10:00:00Z" "| build.yml | 2h ago | failure | **read the run** |"
    cirow build.yml 30 finding "success''${T}yesterday-ish" "| build.yml | - | unreadable run |"

    # A commit pin that is behind its upstream's default branch (#1459), with
    # the clock fixed at $now. The first case is microvm today: someone
    # else's repo, 42 commits ahead of us, the oldest of them 13 days old.
    SHA=0123456789abcdef0123456789abcdef01234567
    revrow() { # expected text, then NAME OWNER AT AGE BRANCH STATUS AHEAD OLDEST
      local want=$1 got
      shift
      got=$(bash ${../pkgs/review.sh} --rev-row "$@" "$now" 2>&1)
      case "$got" in
        *"$want"*) ;;
        *)
          echo "review: rev row for '$*' was: $got" >&2
          echo "  expected it to contain: $want" >&2
          fail=1
          ;;
      esac
    }
    revrow "| microvm | 012345678 (30d) | main | **42 commits behind main since 2026-09-01** |" \
      microvm microvm-nix $SHA 30 main ahead 42 2026-09-01T08:00:00Z
    revrow "| microvm | 012345678 (30d) | 3 behind main | ok |" \
      microvm microvm-nix $SHA 30 main ahead 3 2026-09-12T08:00:00Z
    revrow "| microvm | 012345678 (30d) | at main | ok |" \
      microvm microvm-nix $SHA 30 main identical 0 ""
    revrow "| microvm | 012345678 (30d) | main | **pin is not on main** |" \
      microvm microvm-nix $SHA 30 main diverged 4 ""
    revrow "| microvm | 012345678 (30d) | not comparable | ok |" \
      microvm microvm-nix $SHA 30 "" "" "" ""
    # The boundary: more than 7 whole days is a finding, 7 days 23 hours is not.
    revrow "| microvm | 012345678 (30d) | 5 behind main | ok |" \
      microvm microvm-nix $SHA 30 main ahead 5 2026-09-06T13:00:00Z
    revrow "| microvm | 012345678 (30d) | main | **5 commits behind main since 2026-09-06** |" \
      microvm microvm-nix $SHA 30 main ahead 5 2026-09-06T12:00:00Z
    # Ours moves daily, so its boundary is 48 hours, to the second (#2395).
    # GitHub owner names are case-insensitive.
    revrow "| microvm | 012345678 (30d) | 2 behind main | ok |" \
      microvm olafkfreund $SHA 30 main ahead 2 2026-09-12T12:00:00Z
    revrow "| microvm | 012345678 (30d) | main | **2 commits behind main since 2026-09-12** |" \
      microvm OlafKFreund $SHA 30 main ahead 2 2026-09-12T11:59:59Z

    # The input loop itself, against a stub gh (#2395): which inputs are
    # compared with their default branch, and which commit is sent.
    mkdir loop
    (
      cd loop
      for fn in ours row ok finding rev_row compare_tsv rev_verdict latest_tag; do
        source <(awk -v f="$fn() {" 'index($0, f) == 1 { on = 1; one = /}$/ } on { print } on && (one || /^}$/) { exit }' ${../pkgs/review.sh})
        declare -F "$fn" >/dev/null || { echo "review: could not load $fn" >&2; exit 1; }
      done
      sed -n '/^while IFS=.* read -r name kind repo at modified; do$/,/^done <<<"$inputs"$/p' \
        ${../pkgs/review.sh} > loop.sh
      [ "$(wc -l < loop.sh)" -gt 40 ] || { echo "review: could not load the input loop" >&2; exit 1; }
      old=$(date -u -d '3 days ago' +%Y-%m-%dT%H:%M:%SZ)
      gh() {
        local body
        echo "$2" >> requests
        case "$2" in
          repos/*/tagged/releases/latest) body='{"tag_name":"v1.0.0"}' ;;
          repos/*/tagged/compare/v1.0.0...*) body='{"status":"identical","ahead_by":0,"behind_by":0}' ;;
          repos/*/compare/*...headsha\?per_page=100)
            body="{\"status\":\"ahead\",\"ahead_by\":4,\"commits\":[{\"commit\":{\"committer\":{\"date\":\"$old\"}}}]}" ;;
          repos/*/commits/main) body='{"sha":"headsha"}' ;;
          repos/*/floating | repos/*/tagged) body='{"default_branch":"main"}' ;;
          *) return 1 ;;
        esac
        if [ "''${3-}" = --jq ]; then jq -r "$4" <<<"$body"; else printf '%s' "$body"; fi
      }
      echo '{"nodes":{"root":{"inputs":{"mine":"mine_2"}},"mine_2":{"locked":{"rev":"lockedmine"}}}}' > flake.lock
      m=$(date -d '10 days ago' +%s)
      inputs=$(printf '%s\t%s\t%s\t%s\t%s\n' \
        mine ref olafkfreund/floating '(default)' "$m" \
        theirs ref someone/floating '(default)' "$m" \
        minetag rev olafkfreund/tagged taggedmine "$m" \
        theirtag rev someone/tagged taggedtheirs "$m")
      rows="" findings=0
      source loop.sh
      want="| mine | lockedmin (10d) | main | **4 commits behind main since ''${old%%T*}** |
    | theirs | (default) | 10d old | ok |
    | minetag | taggedmin (10d) | main | **4 commits behind main since ''${old%%T*}** |
    | theirtag | taggedthe (10d) | at v1.0.0 | ok |"
      [ "''${rows%$'\n'}" = "$want" ] || {
        printf 'review: the input loop gave:\n%s\nexpected:\n%s\n' "$rows" "$want" >&2
        exit 1
      }
      grep -qxF 'repos/olafkfreund/floating/compare/lockedmine...headsha?per_page=100' requests || {
        echo "review: a branch-following input was not compared at its locked commit" >&2
        exit 1
      }
    ) || fail=1

    # The live compare, reduced (#1459): the oldest commit we lack is the
    # earliest dated at or after the pin, not the topologically first, which
    # can be an old branch merged later (microvm read 2026-06-23 for a
    # September pin). A body that is not a compare fails, and says nothing.
    ctsv() { # expected, pin, compare JSON
      local got rc=0
      got=$(printf '%s' "$3" | bash ${../pkgs/review.sh} --compare-tsv "$2" 2>&1) || rc=$?
      [ "$got|$rc" = "$1" ] || { echo "review: compare-tsv gave '$got|$rc', expected '$1'" >&2; fail=1; }
    }
    c() { printf '{"commit":{"committer":{"date":"%s"}}}' "$1"; }
    ctsv "ahead''${T}3''${T}2026-09-06T10:00:00Z|0" 2026-09-05T00:00:00Z \
      "{\"status\":\"ahead\",\"ahead_by\":3,\"commits\":[$(c 2026-06-23T00:00:00Z),$(c 2026-09-06T10:00:00Z),$(c 2026-09-10T00:00:00Z)]}"
    ctsv "ahead''${T}1''${T}2026-08-01T00:00:00Z|0" 2026-09-05T00:00:00Z \
      "{\"status\":\"ahead\",\"ahead_by\":1,\"commits\":[$(c 2026-08-01T00:00:00Z)]}"
    ctsv "identical''${T}0''${T}|0" 2026-09-05T00:00:00Z '{"status":"identical","ahead_by":0,"commits":[]}'
    case "$(printf '%s' '{"message":"Not Found"}' | bash ${../pkgs/review.sh} --compare-tsv 2026-09-05T00:00:00Z 2>&1; echo "|$?")" in
      "|0") echo "review: compare-tsv accepted a 404 body" >&2; fail=1 ;;
      *Cannot*) echo "review: compare-tsv printed jq's error on a 404 body" >&2; fail=1 ;;
    esac

    # The held nixpkgs bump (#1459): a draft PR is a finding only once it has
    # sat for more than three days.
    blockedrow() { # expected text, then NUMBER CREATED APIERR
      local want=$1 got
      shift
      got=$(bash ${../pkgs/review.sh} --blocked-row "$1" "$2" "$now" "$3" 2>&1)
      case "$got" in
        *"$want"*) ;;
        *)
          echo "review: blocked row for '$*' was: $got" >&2
          echo "  expected it to contain: $want" >&2
          fail=1
          ;;
      esac
    }
    blockedrow "| nixpkgs bump | - | #7 | **nixpkgs bump blocked since 2026-09-10, #7** |" 7 2026-09-10T11:00:00Z 0
    blockedrow "| nixpkgs bump | - | blocked since 2026-09-13, #7 | ok |" 7 2026-09-13T11:00:00Z 0
    # The boundary: 3 days 23 hours is not yet a finding, 4 days is.
    blockedrow "| nixpkgs bump | - | blocked since 2026-09-10, #7 | ok |" 7 2026-09-10T13:00:00Z 0
    blockedrow "| nixpkgs bump | - | #7 | **nixpkgs bump blocked since 2026-09-10, #7** |" 7 2026-09-10T12:00:00Z 0
    blockedrow "| nixpkgs bump | - | no blocked bump | ok |" "" "" 0
    blockedrow "| nixpkgs bump | - | - | **cannot read pull requests** |" "" "" 1

    carryrow() { # expected text, then STATUS
      local want=$1 got
      shift
      got=$(bash ${../pkgs/review.sh} --carry-row codex "$1" 2>&1)
      case "$got" in
        *"$want"*) ;;
        *)
          echo "review: carry row for '$*' was: $got" >&2
          echo "  expected it to contain: $want" >&2
          fail=1
          ;;
      esac
    }
    carryrow "| cargo carry: codex | needed | still needed | ok |" needed
    carryrow "| cargo carry: codex | inactive | hook absent | ok |" inactive
    carryrow "| cargo carry: codex | dead | - | **nixpkgs carries the fix -- drop codex from pkgs/cargo-system-libs.nix** |" dead
    carryrow "| cargo carry: codex | - | - | **carry status unread** |" ""
    carryrow "| cargo carry: codex | garbage | - | **carry status unread** |" garbage

    carryrows() { # exact output, then status JSON
      local want=$1 got rc=0
      # The packaged review runs under errexit, nounset and pipefail.
      got=$(bash -o errexit -o nounset -o pipefail ${../pkgs/review.sh} --carry-rows "$2" 2>&1) || rc=$?
      [ "$got|$rc" = "$want|0" ] || {
        echo "review: carry rows for '$2' were: $got (exit $rc)" >&2
        echo "  expected exactly: $want" >&2
        fail=1
      }
    }
    unread='| cargo carry | - | - | **carry status unread** |'
    carryrows "" '{}'
    carryrows "$unread" ""
    carryrows "$unread" '[]'
    carryrows "$unread" garbage
    carryrows $'| cargo carry: codex | dead | - | **nixpkgs carries the fix -- drop codex from pkgs/cargo-system-libs.nix** |\n| cargo carry: omp | needed | still needed | ok |' \
      '{"codex":"dead","omp":"needed"}'

    # The edge-only markers (#2402): main's Omarchy against edge's, each at the
    # revision its own lock names. gh and nix are stubs, the script is real.
    mkdir markers
    (
      cd markers
      set -o errexit -o nounset -o pipefail
      for fn in row ok finding edge_markers edge_marker_row; do
        source <(awk -v f="$fn() {" 'index($0, f) == 1 { on = 1; one = /}$/ } on { print } on && (one || /^}$/) { exit }' ${../pkgs/review.sh})
        declare -F "$fn" >/dev/null || { echo "review: could not load $fn" >&2; exit 1; }
      done
      mkdir -p .github/scripts data
      cp ${../.github/scripts/edge-markers.py} .github/scripts/edge-markers.py
      for side in main edge; do
        mkdir -p src/$side/{bin,migrations,install,etc,default/omarchy,default/agents/skills/omarchy}
        echo 'touch ~/.config/x' | tee src/$side/bin/omarchy-both > src/$side/bin/only-$side
        echo true | tee src/$side/bin/both > src/$side/migrations/1.sh
        echo 'both # why' > src/$side/install/base.packages
        printf '{\n  // a comment\n  "both.row": { "label": "Only a label" },\n}\n' > src/$side/default/omarchy/omarchy-menu.jsonc
        echo '| `omarchy bothways` | x |' > src/$side/default/agents/skills/omarchy/SKILL.md
      done
      # Both sides ship the command and both scripts; only edge's 2.sh runs it.
      echo true > src/main/migrations/2.sh
      echo omarchy-both > src/edge/migrations/2.sh
      for l in apps bin-ledger etc-overlay menu-actions menu-exceptions mise-allow \
        omarchy-packages skill-parity user-migration-commands user-migrations; do
        printf '{\n}\n' > data/$l.nix
      done
      echo 'omarchyVersion = "4.6.2";' > flake.nix
      lock() { printf '{"nodes":{"omarchy":{"locked":{"owner":"o","repo":"r","rev":"%s"}}}}\n' "$1"; }
      lock mainrev > flake.lock
      gh() {
        [ "$GH_CASE" = ok ] || return 1
        case "$*" in *"contents/flake.lock?ref=edge"*) lock edgerev ;; *) return 1 ;; esac
      }
      nix() {
        case "$*" in
          *github:o/r/mainrev) echo '{"storePath":"src/main"}' ;;
          *github:o/r/edgerev) echo '{"storePath":"src/edge"}' ;;
          *) return 1 ;;
        esac
      }
      marked() { printf '  "%s" = {\n    reason = "r";\n    edge = "only";\n  };\n' "$1"; }
      ledger() { # name, keys
        local name=$1 k
        shift
        { echo '{'; for k in "$@"; do marked "$k"; done; echo '}'; } > "data/$name.nix"
      }
      ledgers() { ledger bin-ledger "$@"; }
      expect() { # what, exact row
        rows=
        findings=0
        edge_marker_row
        [ "$rows" = "$2"$'\n' ] || { echo "review: $1 was: $rows" >&2; echo "  expected: $2" >&2; exit 1; }
      }
      advice='**drop the old ones with nix run .#review -- --fix-edge-markers, then delete the rows it lists as dead**'
      unread="| edge-only markers | - | - | **cannot read main's or edge's Omarchy** |"
      needed='| edge-only markers | - | all still needed | ok |'

      GH_CASE=ok
      # Reading either lock twice makes one of these two dead or old.
      ledgers only-main only-edge
      expect "a row one side has" "$needed"
      ledgers both only-main
      expect "a marker both have" "| edge-only markers | 1 old, 0 dead | - | $advice |"
      ledgers gone only-edge
      expect "a dead row" "| edge-only markers | 0 old, 1 dead | - | $advice |"

      # Each ledger is asked its own check's question, not "is the name there".
      ledgers
      dead1="| edge-only markers | 0 old, 1 dead | - | $advice |"
      ledger menu-exceptions "Only a label"
      expect "a menu label that is no row" "$dead1"
      ledger menu-exceptions
      ledger skill-parity "group: omarchy both"
      expect "a skill group with a longer name" "$dead1"
      ledger skill-parity
      ledger etc-overlay omarchy/omarchy-menu.jsonc
      expect "an overlay file outside etc" "$dead1"
      ledger etc-overlay
      printf '{\n  "omarchy-both" = {\n    follow = true;\n    reason = "r";\n    edge = "only";\n  };\n}\n' > data/user-migration-commands.nix
      ledger user-migrations 2
      expect "a command and a migration only edge needs" "$needed"
      ledger user-migrations
      ledger user-migration-commands

      printf '{\n  "x" = {\n    edge = "only"; # soon\n  };\n}\n' > data/mise-allow.nix
      expect "a marker with a comment" "$dead1"
      printf '{\n  "x" = {\n    edge  = "only";\n  };\n}\n' > data/mise-allow.nix
      expect "a marker it cannot parse" "$unread"
      rm data/mise-allow.nix
      expect "a missing ledger" "$unread"
      ledger mise-allow
      echo 'omarchyVersion = "edge-1";' > flake.nix
      expect "an edge checkout" "$unread"
      echo 'omarchyVersion = "4.6.2";' > flake.nix

      GH_CASE=failed
      expect "an unread edge lock" "$unread"
      GH_CASE=ok
      echo '{}' > flake.lock
      expect "a lock with no Omarchy" "$unread"
      lock mainrev > flake.lock
      mv src/edge/bin src/edge/nib
      expect "a source with no bin" "$unread"
      mv src/edge/nib src/edge/bin

      # The report calls it, at top level.
      grep -qx edge_marker_row ${../pkgs/review.sh}

      # --fix drops only the marker both have, and leaves menu-actions the bare
      # reason its checker wants. A marker nested in a row is not the row's.
      ledgers both only-main gone
      { echo '{'; marked both.row; echo '}'; } > data/menu-actions.nix
      printf '{\n  "vm" = {\n    differs."x" = {\n      edge = "only";\n    };\n  };\n}\n' > data/etc-overlay.nix
      cp data/etc-overlay.nix nested
      edge_markers --fix > fixed
      cmp nested data/etc-overlay.nix
      [ "$(cat data/menu-actions.nix)" = $'{\n  "both.row" = "r";\n}' ] || { echo "review: menu-actions became:" >&2; cat data/menu-actions.nix >&2; exit 1; }
      [ "$(grep -c 'edge = "only"' data/bin-ledger.nix)" = 2 ]
      grep -q $'^dead\tbin-ledger\tgone$' fixed
      expect "what --fix leaves" "| edge-only markers | 0 old, 1 dead | - | $advice |"
      echo "edge-only markers: all cases passed"
    ) &
    # Not `( ... ) || fail=1`: that turns errexit off inside.
    wait $! || fail=1

    [ "$fail" -eq 0 ] || exit 1

    echo "all $want pins are readable, and every version looks like one"
    echo "and flake.lock still classifies tag, rev and ref pins apart"
    touch $out
  ''
