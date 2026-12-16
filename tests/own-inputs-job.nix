# flake-update.yml's own-inputs job (#2301): each step runs only on its
# condition, the hold sees a PR created today as well as an open one, and the
# arm step's file list admits flake.lock and flake.nix alone. Each condition is
# asserted by exact string, because a substring check accepts an inverted one.
{ pkgs, ... }:
let
  guard = pkgs.writeText "own-inputs-job-guard.py" ''
    import copy
    import pathlib
    import sys
    import yaml

    workflow = yaml.safe_load((pathlib.Path(sys.argv[1]) / "flake-update.yml").read_text())
    HELD = "''${{ steps.hold.outputs.held != 'true' }}"

    def check(doc):
        job = doc["jobs"]["own-inputs"]
        assert job["needs"] == ["pin-proposal", "bump"], "needs"
        assert job.get("if") == "''${{ !cancelled() }}", "!cancelled()"
        steps = job["steps"]
        by_id = {s.get("id"): s for s in steps}
        setup = [s for s in steps if s.get("uses") == "./.github/actions/setup-nix"]
        assert setup and all(s.get("if") == HELD for s in setup), "setup-nix condition"
        assert by_id["move"].get("if") == HELD, "move condition"
        assert by_id["pr"].get("if") == "''${{ steps.move.outputs.changed == 'true' }}", "pr condition"
        arm = [s for s in steps if s.get("name", "").startswith("Arm auto-merge")]
        assert len(arm) == 1 and arm[0].get("if") == "''${{ steps.pr.outputs.pull-request-number != ''' }}", "arm condition"
        hold = by_id["hold"]["run"]
        assert "--head update/own-inputs --state all" in hold, "hold query --state all"
        assert "date -u +%F" in hold and "startswith($d)" in hold, "hold on today's date"

    def step(d, key, value):
        return next(s for s in d["jobs"]["own-inputs"]["steps"] if s.get(key) == value)

    check(workflow)
    print("own-inputs job guard passes")
    for name, mutate in (
        ("needs", lambda d: d["jobs"]["own-inputs"].update({"needs": ["bump"]})),
        ("!cancelled() deleted", lambda d: d["jobs"]["own-inputs"].pop("if")),
        ("setup-nix condition deleted", lambda d: step(d, "uses", "./.github/actions/setup-nix").pop("if")),
        ("move condition deleted", lambda d: step(d, "id", "move").pop("if")),
        ("pr condition deleted", lambda d: step(d, "id", "pr").pop("if")),
        ("pr condition inverted", lambda d: step(d, "id", "pr").update({"if": "''${{ steps.move.outputs.changed != 'true' }}"})),
        ("arm condition deleted", lambda d: [s.pop("if") for s in d["jobs"]["own-inputs"]["steps"] if s.get("name", "").startswith("Arm auto-merge")]),
        ("hold query back to --state open", lambda d: step(d, "id", "hold").update({"run": step(d, "id", "hold")["run"].replace("--state all", "--state open")})),
    ):
        broken = copy.deepcopy(workflow)
        mutate(broken)
        try:
            check(broken)
        except (AssertionError, KeyError) as exc:
            print(f"control fails: {name} ({exc})")
        else:
            sys.exit(f"control passed: {name}")
  '';
in
pkgs.runCommand "nixarchy-own-inputs-job"
  {
    workflows = ../.github/workflows;
    nativeBuildInputs = [
      (pkgs.python3.withPackages (ps: [ ps.pyyaml ]))
      pkgs.bash
      pkgs.jq
      pkgs.gawk
      pkgs.coreutils
    ];
  }
  ''
    set -euo pipefail
    python ${guard} "$workflows"

    # The arm step's file-list guard, run as written in the workflow.
    awk '/^          files=\$\(jq/ { c = 1 } c { l = $0; sub(/^          /, "", l); print l } /^          esac$/ { c = 0 }' \
      "$workflows/flake-update.yml" > fileguard.sh
    grep -q '^case "\$files" in$' fileguard.sh || { echo "FAIL: the arm step's file guard was not found" >&2; exit 1; }
    files_of() { jq -n --args '{files: [$ARGS.positional[] | {filename: .}]}' "$@"; }
    guarded() { (cmp=$1; pr=7; . ./fileguard.sh) 2>&1; }
    guarded "$(files_of flake.nix flake.lock)" || { echo "FAIL: flake.lock and flake.nix refused" >&2; exit 1; }
    guarded "$(files_of flake.lock)" || { echo "FAIL: flake.lock alone refused" >&2; exit 1; }
    if msg=$(guarded "$(files_of flake.lock flake.nix README.md)"); then
      echo "FAIL: a third file passed the arm step's file guard" >&2; exit 1
    fi
    case "$msg" in
      *README.md*) echo "file guard refuses a third file: $msg" ;;
      *) echo "FAIL: the refusal does not name README.md: $msg" >&2; exit 1 ;;
    esac

    # The title's names, run as written: three names at most, else a count.
    awk '/# A title holds 256/ { c = 1 } c { l = $0; sub(/^            /, "", l); print l } c && /^            fi$/ { c = 0 }' \
      "$workflows/flake-update.yml" > names.sh
    grep -q '^fi$' names.sh || { echo "FAIL: the title's names block was not found" >&2; exit 1; }
    names_of() { (moved=$(printf '%s\n' "$@" | sed '/^$/d'); . ./names.sh); }
    [ "$(names_of nixi nixarchy-a)" = "names=nixi nixarchy-a" ] || { echo "FAIL: two names not listed: $(names_of nixi nixarchy-a)" >&2; exit 1; }
    many=$(names_of $(for i in $(seq 18); do echo "nixarchy-input-number-$i"; done))
    [ "$many" = "names=18 inputs" ] || { echo "FAIL: eighteen names not counted: $many" >&2; exit 1; }
    touch "$out"
  ''
