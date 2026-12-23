# The pure modes of .github/scripts/pin-fix.sh, against fixtures (#1459).
#
# pin-fix.sh decides whether a nixpkgs bump may be answered with a proposed move
# of a commit-pinned input, and whether a bump PR touches nothing but nixpkgs.
# Both are decisions that fail OPEN when wrong -- a move proposed for an input
# that is not ours to move, an auto-merge armed on a PR that carries more than
# the bump -- so each refusal and each acceptance is asserted here.
#
# The shas are read from the real flake.lock inside the build, not written
# here: they change whenever a pin moves. The probe table is checked at
# evaluation time, because a sandboxed check cannot run `nix eval`.
{ inputs, pkgs, ... }:
let
  inherit (pkgs) lib;
  table = import ../data/pin-fix.nix;
  system = "x86_64-linux";
  has = set: path: lib.hasAttrByPath (lib.splitString "." path) set;
  # A probe is an installable without `.#`: `checks.<system>.x` names a check,
  # a bare name resolves under packages.
  exists =
    probe:
    let
      checksPrefix = "checks.${system}.";
    in
    if lib.hasPrefix checksPrefix probe then
      builtins.elem (lib.removePrefix checksPrefix probe) (
        builtins.attrNames inputs.self.checks.${system}
      )
    else
      has inputs.self.packages.${system} probe;
  missing = lib.filterAttrs (_: row: !exists row.probe) table;
in
assert lib.assertMsg (missing == { })
  "data/pin-fix.nix: probe target does not exist in this flake for: ${lib.concatStringsSep ", " (builtins.attrNames missing)}";
pkgs.runCommand "nixarchy-pin-fix"
  {
    nativeBuildInputs = with pkgs; [
      bash
      jq
      coreutils
      gnugrep
      gnused
      gawk
      diffutils
      git
    ];
  }
  ''
    set +e # the checks below read exit statuses on purpose
    P=${../.github/scripts/pin-fix.sh}
    printf '%s' '${builtins.toJSON table}' > pin-table.json
    fail=0
    expect() { # name, wanted, got
      if [ "$2" != "$3" ]; then
        echo "FAIL $1: wanted '$2', got '$3'" >&2
        fail=1
      fi
    }
    expect_prefix() { # name, wanted prefix, got
      case "$3" in
        "$2"*) ;;
        *) echo "FAIL $1: wanted '$2...', got '$3'" >&2; fail=1 ;;
      esac
    }

    # ---- --decide
    NEW=$(printf 'a%.0s' $(seq 40))
    cmp_json() { jq -n --arg s "$1" --argjson n "$2" '{status: $s, ahead_by: $n}' > c.json; }
    cmp_json ahead 42;      expect "decide ahead 42" "move $NEW 42" "$(bash $P --decide microvm-nix c.json $NEW)"
    cmp_json ahead 100;     expect_prefix "decide ahead 100" "move " "$(bash $P --decide microvm-nix c.json $NEW)"
    cmp_json ahead 101;     expect_prefix "decide ahead 101" "refuse" "$(bash $P --decide microvm-nix c.json $NEW)"
    cmp_json ahead 0;       expect_prefix "decide ahead 0" "refuse" "$(bash $P --decide microvm-nix c.json $NEW)"
    cmp_json identical 0;   expect_prefix "decide identical" "refuse" "$(bash $P --decide microvm-nix c.json $NEW)"
    cmp_json diverged 5;    expect_prefix "decide diverged" "refuse" "$(bash $P --decide microvm-nix c.json $NEW)"
    cmp_json behind 5;      expect_prefix "decide behind" "refuse" "$(bash $P --decide microvm-nix c.json $NEW)"
    cmp_json ahead 3;       expect_prefix "decide bad sha" "refuse" "$(bash $P --decide microvm-nix c.json not-a-sha)"
    expect_prefix "decide own repo" "refuse" "$(bash $P --decide olafkfreund c.json $NEW)"

    # ---- --select: the proposal job's fixed-clock release and age gate
    select_pin() {
      jq -n --arg name "$1" --arg owner "$2" --arg ref "$3" --arg old "$4" \
        --arg release "$5" --arg tag_status "$6" --arg status "$7" \
        --argjson ahead "$8" --arg oldest "$9" \
        '{name:$name, owner:$owner, ref:$ref, old:$old,
          pin_date:"2026-01-01T00:00:00Z",
          release:$release, tag_status:$tag_status,
          compare:{status:$status, ahead_by:$ahead,
            commits:[{commit:{committer:{date:$oldest}}}]}}' > select.json
      bash $P --select select.json "$NEW" 1795694400 pin-table.json
    }
    OLD=$(printf 'b%.0s' $(seq 40))
    expect_prefix "select eight days" "move " "$(select_pin microvm microvm-nix "$OLD" "$OLD" none identical ahead 1 2026-11-18T12:00:00Z)"
    expect_prefix "select seven days 23 hours" "refuse" "$(select_pin microvm microvm-nix "$OLD" "$OLD" none identical ahead 1 2026-11-18T13:00:00Z)"
    expect_prefix "select old pin, recent missing commit" "refuse" "$(select_pin microvm microvm-nix "$OLD" "$OLD" none identical ahead 2 2026-11-25T12:00:00Z)"
    expect_prefix "select unlisted" "refuse" "$(select_pin unknown upstream "$OLD" "$OLD" none identical ahead 1 2026-11-18T12:00:00Z)"
    expect_prefix "select branch" "refuse" "$(select_pin microvm microvm-nix main "$OLD" none identical ahead 1 2026-11-18T12:00:00Z)"
    expect_prefix "select own repo" "refuse" "$(select_pin microvm OLAFKFREUND "$OLD" "$OLD" none identical ahead 1 2026-11-18T12:00:00Z)"
    expect_prefix "select missing release" "refuse" "$(select_pin microvm microvm-nix "$OLD" "$OLD" v2 behind ahead 1 2026-11-18T12:00:00Z)"
    expect_prefix "select identical" "refuse" "$(select_pin microvm microvm-nix "$OLD" "$OLD" none identical identical 0 2026-11-18T12:00:00Z)"
    expect_prefix "select diverged" "refuse" "$(select_pin microvm microvm-nix "$OLD" "$OLD" none identical diverged 1 2026-11-18T12:00:00Z)"
    printf '{bad json' > select.json
    expect_prefix "select malformed" "refuse" "$(bash $P --select select.json "$NEW" 1795694400 pin-table.json 2>/dev/null)"

    # Run the workflow's discovery and rotation with the real request cap.
    # On day three, three release refusals must not starve zen-browser.
    awk '/^            release=none$/ { copy=1 }
         /^            verdict=/ { copy=0 }
         copy { sub(/^            /, ""); print }' ${../.github/workflows/flake-update.yml} > discover.sh
    awk '/^          rows=\$\(printf/ {
      sub(/^          /, ""); print
      getline; sub(/^          /, ""); print
    }' ${../.github/workflows/flake-update.yml} > rotate.sh
    RUNNER_TEMP=$PWD
    GITHUB_STEP_SUMMARY=$PWD/summary
    echo 0 > "$RUNNER_TEMP/pin-api-count"
    upstream_api() {
      local n
      n=$(cat "$RUNNER_TEMP/pin-api-count")
      [ "$n" -lt 20 ] || return 1
      echo "$((n + 1))" > "$RUNNER_TEMP/pin-api-count"
      case "$1" in
        */releases/latest) [ "$name" = zen-browser ] && echo v1 || return 1 ;;
        */tags) echo v1 ;;
        */compare/v1...*) [ "$name" = zen-browser ] && echo identical || echo behind ;;
        */commits/*) echo "$NEW" ;;
        # Over 128 KiB, as a real reply with files is: one argument cannot hold it (#2005).
        */compare/*) jq -n '{status:"ahead",ahead_by:1,
          commits:[{commit:{committer:{date:"2026-11-18T12:00:00Z"}}}],
          files:[range(0;3000)|{patch:("x"*60)}]}' ;;
        *) echo main ;;
      esac
    }
    proposed=
    date() { [ "$*" != '-u +%j' ] || { echo 003; return; }; command date "$@"; }
    rows=$(printf '%s\n' microvm sops-nix mcp-servers-nix zen-browser)
    . ./rotate.sh
    for name in $rows; do
      repo="upstream/$name"
      owner=upstream
      ref=$OLD
      old=$OLD
      modified=1767225600
      [ "$(cat "$RUNNER_TEMP/pin-api-count")" -lt 20 ] || break
      . ./discover.sh
      verdict=$(bash $P --select "$RUNNER_TEMP/pin-facts.json" "$new" 1795694400 pin-table.json)
      [[ $verdict != move\ * ]] || proposed=$name
    done
    expect "fourth candidate proposed within budget" zen-browser "$proposed"

    # ---- --replace, on a copy of the real flake.nix
    rev_of() { jq -r --arg n "$1" '.nodes[$n].locked.rev' ${../flake.lock}; }
    for in in microvm zen-browser; do
      cp ${../flake.nix} f.nix; chmod u+w f.nix
      bash $P --replace f.nix $in "$(rev_of $in)" $NEW || { echo "FAIL replace $in: non-zero" >&2; fail=1; }
      expect "replace $in changes one line" "1" "$(diff ${../flake.nix} f.nix | grep -c '^>')"
      expect "replace $in writes the full sha" "1" "$(grep -cF "/$NEW\"" f.nix)"
      # every other pinned url is byte-identical
      expect "replace $in leaves the other urls" \
        "$(grep 'url = "github:' ${../flake.nix} | grep -vF "$(rev_of $in | cut -c1-12)" | md5sum)" \
        "$(grep 'url = "github:' f.nix | grep -vF "$NEW" | md5sum)"
    done
    cp ${../flake.nix} f.nix; chmod u+w f.nix
    if bash $P --replace f.nix microvm "$(printf 'b%.0s' $(seq 40))" $NEW 2>/dev/null; then
      echo "FAIL replace: accepted an old sha that is not in the file" >&2; fail=1
    fi
    cmp ${../flake.nix} f.nix || { echo "FAIL replace: file changed on refusal" >&2; fail=1; }
    if bash $P --replace f.nix zen-browser "$(rev_of microvm)" $NEW 2>/dev/null; then
      echo "FAIL replace: accepted a prefix mismatch" >&2; fail=1
    fi
    cmp ${../flake.nix} f.nix || { echo "FAIL replace: file changed on mismatch" >&2; fail=1; }
    # the same url twice: not exactly one occurrence
    cp ${../flake.nix} dup.nix; chmod u+w dup.nix
    grep -F 'url = "github:microvm-nix/microvm.nix/' ${../flake.nix} >> dup.nix
    cp dup.nix dup.orig
    if bash $P --replace dup.nix microvm "$(rev_of microvm)" $NEW 2>/dev/null; then
      echo "FAIL replace: accepted a url present twice" >&2; fail=1
    fi
    cmp dup.orig dup.nix || { echo "FAIL replace: file changed on duplicate" >&2; fail=1; }

    # ---- --moved
    L=${../flake.lock}
    jq '.nodes.microvm.locked.rev = "1111111111111111111111111111111111111111"' $L > mv.lock
    jq '.nodes.microvm.locked.rev = "1111111111111111111111111111111111111111"
        | .nodes.spectrum.locked.rev = "2"' $L > mvs.lock
    jq '.nodes.root.inputs.extra = "x"' $L > add.lock
    jq '.nodes.nixpkgs_2.locked.rev = "3"' $L > np.lock
    jq '.nodes.nixpkgs_2.locked.rev = "3" | .nodes.microvm.locked.rev = "1"' $L > npmv.lock
    jq '.nodes.nixpkgs_3 = .nodes.nixpkgs_2 | del(.nodes.nixpkgs_2)
        | .nodes.root.inputs.nixpkgs = "nixpkgs_3"' $L > ren.lock
    expect "moved microvm" "microvm" "$(bash $P --moved $L mv.lock)"
    expect "moved microvm + spectrum" "microvm" "$(bash $P --moved $L mvs.lock)"
    expect "moved nothing" "" "$(bash $P --moved $L $L)"
    bash $P --moved $L add.lock >/dev/null 2>&1; expect "moved added input" "2" "$?"

    # ---- --only-nixpkgs
    bash $P --only-nixpkgs $L np.lock;   expect "only-nixpkgs nixpkgs" "0" "$?"
    bash $P --only-nixpkgs $L mv.lock;   expect "only-nixpkgs microvm" "1" "$?"
    bash $P --only-nixpkgs $L npmv.lock; expect "only-nixpkgs nixpkgs+microvm" "1" "$?"
    bash $P --only-nixpkgs $L ren.lock;  expect "only-nixpkgs renamed node" "1" "$?"
    printf 'flake.lock\n' > files-lock; printf 'flake.lock\nflake.nix\n' > files-more; : > files-none
    bash $P --only-nixpkgs $L np.lock files-lock; expect "only-nixpkgs files lock" "0" "$?"
    bash $P --only-nixpkgs $L np.lock files-more; expect "only-nixpkgs files +flake.nix" "1" "$?"
    bash $P --only-nixpkgs $L np.lock files-none; expect "only-nixpkgs files none" "1" "$?"

    # ---- --intact: a moved input keeps what it follows, and brings no nixpkgs
    jq '.nodes.microvm.inputs.nixpkgs = "nixpkgs_9" | .nodes.nixpkgs_9 = .nodes.nixpkgs_2' mvs.lock > own.lock
    jq '.nodes.microvm.inputs.nixpkgs = ["nixpkgs-stable"]' mvs.lock > refollow.lock
    bash $P --intact $L mvs.lock microvm;      expect "intact microvm + spectrum" "0" "$?"
    bash $P --intact $L own.lock microvm;      expect "intact own nixpkgs" "1" "$?"
    bash $P --intact $L refollow.lock microvm; expect "intact follows changed" "1" "$?"
    jq '.nodes.nixpkgs_9 = .nodes.nixpkgs_2 | .nodes.spectrum.inputs = {nixpkgs: "nixpkgs_9"}' mvs.lock > deep.lock
    bash $P --intact $L deep.lock microvm;     expect "intact nixpkgs added below" "1" "$?"

    # ---- --own: our own inputs and how each is pinned (#2301)
    A1=$(printf 'a%.0s' $(seq 40)); A2=$(printf 'c%.0s' $(seq 40)); H1=$(printf 'd%.0s' $(seq 40)); T1=$(printf 'e%.0s' $(seq 40))
    gh_node() { jq -n --arg o "$1" --arg r "$2" --arg rev "$3" --argjson orig "$4" --argjson in "$5" \
      '{inputs:$in, locked:{type:"github", owner:$o, repo:$r, rev:$rev}, original:({type:"github", owner:$o, repo:$r} + $orig)}'; }
    jq -n --argjson a "$(gh_node o nixarchy-a "$A1" "{\"rev\":\"$A1\"}" '{"nixpkgs":["nixpkgs"]}')" \
      --argjson ni "$(gh_node o nixi-repo n1 '{}' '{}')" \
      --argjson h "$(gh_node o held-one "$H1" "{\"rev\":\"$H1\"}" '{}')" \
      --argjson t "$(gh_node t third "$T1" "{\"rev\":\"$T1\"}" '{"nixpkgs":["nixpkgs"]}')" \
      --argjson np "$(gh_node NixOS nixpkgs p1 '{"ref":"nixos-unstable"}' '{}')" \
      '{version:7, root:"root", nodes:{root:{inputs:{"nixarchy-a":"nixarchy-a", nixi:"nixi", "held-one":"held-one", third:"third", nixpkgs:"nixpkgs"}},
        "nixarchy-a":$a, nixi:$ni, "held-one":$h, third:$t, nixpkgs:$np}}' > ob.lock
    jq --argjson p "$(gh_node o pinned-tag p1 '{"ref":"v1"}' '{}')" \
      '.nodes["pinned-tag"] = $p | .nodes.root.inputs["pinned-tag"] = "pinned-tag"' ob.lock > obt.lock
    printf '%s\n' '{' '  inputs = {' '    nixarchy-a = {' "      url = \"github:o/nixarchy-a/$A1\";" \
      '      inputs.nixpkgs.follows = "nixpkgs";' '    };' '    nixi = {' '      url = "github:o/nixi-repo";' '    };' \
      '    held-one = {' "      url = \"github:o/held-one/$H1\";" '    };' '    pinned-tag = {' '      url = "github:o/pinned-tag/v1";' '    };' \
      '    third = {' "      url = \"github:t/third/$T1\";" '      inputs.nixpkgs.follows = "nixpkgs";' '    };' \
      '    nixpkgs = {' '      url = "github:NixOS/nixpkgs/nixos-unstable";' '    };' '  };' '}' > ob.nix
    sed "s/$A1/$A2/" ob.nix > on.nix
    printf '{"held-one":"fixture"}' > held.json
    export PIN_FIX_HELD=$PWD/held.json
    expect "own lists ours" "$(printf 'nixarchy-a commit\nnixi branch')" "$(bash $P --own ob.lock ob.nix o)"
    msg=$(bash $P --own obt.lock ob.nix o 2>&1); rc=$?
    expect "own refuses a tag (rc)" "1" "$rc"; expect "own refuses a tag" "own: refused pinned-tag: pinned to a ref" "$msg"

    # ---- --own-only: every refusal names what it refused
    mv_ours='.nodes["nixarchy-a"].locked.rev = $a2 | .nodes["nixarchy-a"].original.rev = $a2 | .nodes.nixi.locked.rev = "n2"'
    oo() { # name, wanted rc, wanted message, new lock jq, [base lock], [new flake]
      jq --arg a2 "$A2" "$4" "''${5:-ob.lock}" > oo.lock
      msg=$(bash $P --own-only "''${5:-ob.lock}" oo.lock ob.nix "''${6:-on.nix}" o 2>&1); rc=$?
      expect "own-only $1 (rc)" "$2" "$rc"; expect "own-only $1" "$3" "$msg"
    }
    oo "accepts ours" 0 "" "$mv_ours"
    oo "nothing moved" 0 "own-only: nothing moved" "." ob.lock ob.nix
    oo "nixpkgs too" 1 "own-only: refused nixpkgs: not ours" "$mv_ours | .nodes.nixpkgs.locked.rev = \"p2\""
    oo "third" 1 "own-only: refused third: not ours" "$mv_ours | .nodes.third.locked.rev = \"t2\""
    oo "pinned-tag moved" 2 "own: refused pinned-tag: pinned to a ref" "$mv_ours | .nodes[\"pinned-tag\"].locked.rev = \"p2\"" obt.lock
    oo "pinned-tag present" 2 "own: refused pinned-tag: pinned to a ref" "$mv_ours" obt.lock
    oo "moved follows changed" 1 "own-only: refused nixarchy-a: follows changed" "$mv_ours | .nodes[\"nixarchy-a\"].inputs.nixpkgs = [\"nixi\"]"
    oo "unmoved follows changed" 1 "own-only: refused third: follows changed" "$mv_ours | .nodes.third.inputs.nixpkgs = [\"nixi\"]"
    oo "follows added" 1 "own-only: refused nixi: follows changed" "$mv_ours | .nodes.nixi.inputs.nixpkgs = [\"nixpkgs\"]"
    oo "nixpkgs added" 1 "own-only: refused nixpkgs_2: nixpkgs added" "$mv_ours | .nodes.nixpkgs_2 = .nodes.nixpkgs | .nodes.nixi.inputs.nixpkgs = \"nixpkgs_2\""
    oo "root added" 2 "own-only: refused extra: root input added" "$mv_ours | .nodes.root.inputs.extra = \"nixi\""
    oo "held moved" 1 "own-only: refused held-one: not ours" "$mv_ours | .nodes[\"held-one\"].locked.rev = \"h2\""
    oo "destination repository" 1 "own-only: refused nixi: destination repository changed" "$mv_ours | .nodes.nixi.locked.owner = \"evil\""
    oo "lock-only commit move" 1 "own-only: refused nixarchy-a: flake.nix pin does not match the new lock" "$mv_ours" ob.lock ob.nix
    jq '.nodes.third.inputs.dep = "dep" | .nodes.dep = {locked:{type:"github", owner:"t", repo:"dep", rev:"d1"}, original:{type:"github", owner:"t", repo:"dep"}}' ob.lock > obd.lock
    oo "unmoved dependency" 1 "own-only: refused third: dependency tree changed outside the moved inputs" "$mv_ours | .nodes.dep.locked.rev = \"d2\"" obd.lock
    jq '.nodes.third.inputs.nixi = ["nixi"]' ob.lock > obf.lock
    oo "unmoved follows a moved one" 0 "" "$mv_ours" obf.lock
    sed 's/nixos-unstable/nixos-26.05/' on.nix > onx.nix
    oo "other flake.nix line" 1 "own-only: refused flake.nix: unexpected change at line 21" "$mv_ours" ob.lock onx.nix

    # The real tree: no own input is pinned to a ref, and the held list holds.
    printf '%s' '${builtins.toJSON (import ../data/own-inputs.nix).held}' > real-held.json
    real=$(PIN_FIX_HELD=$PWD/real-held.json bash $P --own ${../flake.lock} ${../flake.nix} olafkfreund 2>&1); rc=$?
    expect "own real tree (rc)" "0" "$rc"
    expect "own real tree holds mcp-nixarchy" "" "$(grep '^mcp-nixarchy ' <<<"$real")"
    expect "own real tree: nix-skills moves daily" "nix-skills commit" "$(grep '^nix-skills ' <<<"$real")"
    expect "own real tree: nixi follows a branch" "nixi branch" "$(grep '^nixi ' <<<"$real")"
    unset PIN_FIX_HELD

    # ---- --sanitize and --quote-subject. The markers are built from parts so
    # this file never holds one (AGENTS.md section 8).
    s1="[ Ski""p  CI ]"; s2="[CI sk""ip]"; s3="[No ""Ci]"; s4="[skip ""ACTIONS]"; s5="[actions ""skip]"
    san=$(printf 'a %s b %s c %s d %s e %s f [keep]\n' "$s1" "$s2" "$s3" "$s4" "$s5" | bash $P --sanitize)
    expect "sanitize" "a (skip-ci marker removed) b (skip-ci marker removed) c (skip-ci marker removed) d (skip-ci marker removed) e (skip-ci marker removed) f [keep]" "$san"
    expect "quote-subject" '`Fix @user and #12 code`' "$(printf 'Fix @user and #12 `code`\n' | bash $P --quote-subject)"

    # ---- --owner
    T='Generated by .github/workflows/flake-update.yml.'
    owner() { printf '%s' "$1" > o.json; bash $P --owner o.json; }
    expect "owner no branch" "writable " "$(owner '{"branch_exists":false,"pr":null,"commits":[],"bot":"b"}')"
    expect "owner no pr" "writable " "$(owner '{"branch_exists":true,"pr":null,"commits":[],"bot":"b"}')"
    expect "owner closed pr" "writable " "$(owner '{"branch_exists":true,"pr":{"number":7,"isDraft":true,"author":"h","state":"CLOSED"},"commits":[],"bot":"b"}')"
    expect "owner bot draft" "writable 7" "$(owner '{"branch_exists":true,"pr":{"number":7,"isDraft":true,"author":"b","state":"OPEN"},"commits":[{"message":"x\n\n'"$T"'"}],"bot":"b"}')"
    expect_prefix "owner human commit" "held" "$(owner '{"branch_exists":true,"pr":{"number":7,"isDraft":true,"author":"b","state":"OPEN"},"commits":[{"message":"x\n\n'"$T"'"},{"message":"fix"}],"bot":"b"}')"
    expect_prefix "owner ready pr" "held" "$(owner '{"branch_exists":true,"pr":{"number":7,"isDraft":false,"author":"b","state":"OPEN"},"commits":[],"bot":"b"}')"
    expect_prefix "owner other author" "held" "$(owner '{"branch_exists":true,"pr":{"number":7,"isDraft":true,"author":"h","state":"OPEN"},"commits":[],"bot":"b"}')"

    # ---- --table and --nixpkgs-rev (flake-update.yml's summaries and comment marker)
    expect "table" "$(printf '| target | error |\n|---|---|\n| `.#a` | x \\| y |')" \
      "$(printf '.#a\tx | y\n' | bash $P --table)"
    expect "nixpkgs-rev" "$(jq -r '.nodes.nixpkgs_2.locked.rev' $L)" "$(bash $P --nixpkgs-rev $L)"

    [ "$fail" = 0 ] || exit 1
    touch $out
  ''
