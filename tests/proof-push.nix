{ pkgs, ... }:
# The proof push, run against a stubbed cache and a stubbed nix.
#
# Three properties, each of which was false on 2026-09-16 and is why an
# eviction on 2026-09-15 became a day-long outage (#727, #728, #729):
#
#   - a job that is KILLED still leaves behind the proofs it already earned.
#     The old code pushed once, after `nix build` returned, so three jobs that
#     died mid-build (14 min, 17 min, 45m00s) pushed nothing at all and every
#     run began where the last began;
#   - a result that cannot BE a proof is a category, not a failure. checks.nixi
#     is the nixi package -- 92 paths, 567 MB -- so the old script exited 1 on
#     every run forever, and `|| true` in the caller then discarded it. Exit 1
#     with 39 of 40 pushed was indistinguishable from exit 1 with 0 of 40;
#   - a push that genuinely fails still exits non-zero, or the first property
#     is bought by making the script unable to report anything.
#
# nix and cachix are stubs; the scripts are the real files, copied together
# because build-unless-proven.sh calls its siblings by path.
let
  manifest = {
    install = {
      drvPath = "/nix/store/11111111111111111111111111111111-install.drv";
      output = "/nix/store/44444444444444444444444444444444-install";
    };
    free-space = {
      drvPath = "/nix/store/22222222222222222222222222222222-free-space.drv";
      output = "/nix/store/55555555555555555555555555555555-free-space";
    };
    installer-refusal = {
      drvPath = "/nix/store/33333333333333333333333333333333-installer-refusal.drv";
      output = "/nix/store/66666666666666666666666666666666-installer-refusal";
    };
  };
  manifestFile = rows: builtins.toFile "install-proof.json" (builtins.toJSON rows);
in
pkgs.runCommand "nixarchy-proof-push"
  {
    nativeBuildInputs = with pkgs; [
      bash
      coreutils
      gnugrep
      gnused
      jq
      (python3.withPackages (ps: [ ps.pyyaml ]))
    ];
    buildUnlessProven = ../.github/scripts/build-unless-proven.sh;
    cachixPush = ../.github/scripts/cachix-push.sh;
    generatedChecks = ../.github/scripts/generated-checks.sh;
    alreadyProven = ../.github/scripts/already-proven.sh;
    installWorkflow = ../.github/workflows/install-check.yml;
    vmHostSample = ../.github/scripts/vm-host-sample.sh;
    installManifest = manifestFile manifest;
    collapsedManifest = manifestFile (manifest // { install = manifest.install.output; });
  }
  ''
        mkdir -p stubs sut calls
        work=$PWD
        cp "$buildUnlessProven" sut/build-unless-proven.sh
        cp "$cachixPush" sut/cachix-push.sh
        chmod +w sut/*.sh

        # already-proven.sh says everything needs building, so the slicing is what
        # is under test rather than the cache lookup.
        cat > sut/already-proven.sh <<'EOF'
    #!/usr/bin/env bash
    # The real script's contract: <name><TAB><drvPath><TAB><outPath>, saying
    # everything needs building. A name in NO_DRV comes back with both path
    # fields EMPTY -- the refusal path, and a check that would not evaluate --
    # so the caller's fallback to the attribute is exercised, not assumed.
    for c in "$@"; do
      case " ''${NO_DRV:-} " in
        *" $c "*) printf '%s\t\t\n' "$c" ;;
        *) printf '%s\t/nix/store/drv-%s.drv\t/nix/store/out-%s\n' "$c" "$c" "$c" ;;
      esac
    done
    EOF

        # A nix stub whose `build` records the slice and, for the poisoned name,
        # blocks -- which is how a runner dying or a timeout arriving mid-build
        # looks from inside the script.
        cat > stubs/nix <<'EOF'
    #!/usr/bin/env bash
    # The last word of the command line is the installable; a fake out-path is
    # derived from its attribute name so a push can be attributed to a check.
    last=''${*##* }
    case "$1" in
      build)
        echo "BUILD $*" >> "$CALLS/build"
        # POISON names the check this build blocks on, which is how a runner dying
        # or a timeout arriving mid-build looks from inside the script. Defaulted
        # to a name no test uses: an empty POISON would make `*".$POISON"` match
        # every argument and hang every build.
        # Both spellings: a slice is built by drvPath now (#738), and by attribute
      # on the fallback path. Matching only ".<name>" stopped simulating the
      # kill the moment the caller started passing derivations -- the ratchet
      # case then "passed" with eight pushes instead of five.
      for a in "$@"; do
        case "$a" in
          *".''${POISON:-__no_such_check__}" | *"drv-''${POISON:-__no_such_check__}.drv"*) sleep 300 ;;
        esac
      done
        ;;
      eval) printf '/nix/store/fake-%s' "''${last##*.}" ;;
      path-info)
        case "$*" in
          # NAR_SIZE, not SIZE: SIZE is set in some interactive environments, and a
          # default that the environment can answer for is not a default at all
          # (AGENTS.md section 1).
          *--json*) printf '[{"narSize":%s}]' "''${NAR_SIZE:-112}" ;;
          *) echo /nix/store/fake ;;
        esac
        ;;
    esac
    EOF

        cat > stubs/cachix <<'EOF'
    #!/usr/bin/env bash
    echo "PUSH $3" >> "$CALLS/push"
    [ "''${PUSH_FAILS:-0}" = 1 ] && exit 1
    exit 0
    EOF

        # The sandbox has no /usr/bin/env, and build-unless-proven.sh execs its
        # siblings by path -- so a `#!/usr/bin/env bash` stub is "bad interpreter"
        # here and the script sees an empty list. Point every shebang at the bash
        # this derivation actually has.
        for f in stubs/* sut/*.sh; do
          sed -i "1s|.*|#!$(command -v bash)|" "$f"
        done
        chmod +x stubs/* sut/*.sh
        export PATH=$work/stubs:$PATH CALLS=$work/calls
        export XDG_CONFIG_HOME=$work/config
        mkdir -p "$XDG_CONFIG_HOME/cachix"
        echo stub > "$XDG_CONFIG_HOME/cachix/cachix.dhall"

        # ---- 1. a killed job keeps what it proved (#727) ----
        rm -f calls/*; : > calls/push
        POISON=f timeout 5 bash sut/build-unless-proven.sh a b c d e f g h > ratchet.log 2>&1 || true
        pushed=$(grep -c '^PUSH' calls/push || true)
        # Exactly five, not "at least": if the kill never landed, both slices push
        # and a >= assertion passes without ever testing the thing it is named for.
        [ "$pushed" = 5 ] || {
          echo "a job killed during the second slice kept $pushed proofs; the first" >&2
          echo "slice of five should have survived -- the step is not a ratchet" >&2
          echo "--- script output ---" >&2; cat ratchet.log >&2 || true
          echo "--- builds ---" >&2; cat calls/build >&2 || true
          echo "--- pushes ---" >&2; cat calls/push >&2 || true
          exit 1
        }
        echo "a killed job keeps the proofs it already earned ($pushed of them)"

        # PROOF_BATCH governs the slice, so the cost can be tuned from a workflow.
        rm -f calls/*; : > calls/build
        PROOF_BATCH=2 bash sut/build-unless-proven.sh a b c d >/dev/null 2>&1
        [ "$(grep -c '^BUILD' calls/build)" = 2 ] || {
          echo "PROOF_BATCH=2 over four checks did not produce two builds" >&2
          cat calls/build >&2
          exit 1
        }
        echo "PROOF_BATCH sets the slice size"

        # ---- 2. unproofable is a category, not a failure (#729) ----
        rm -f calls/*; : > calls/push
        bash sut/cachix-push.sh --proof a b > small.log 2>&1 && rc=0 || rc=$?
        [ "$rc" = 0 ] || { echo "a run with nothing unproofable exited $rc" >&2; cat small.log >&2; exit 1; }
        grep -q '2 pushed, 0 skipped' small.log || {
          echo "the summary line does not report two pushed and none skipped:" >&2
          cat small.log >&2
          exit 1
        }

        # A 567 MB result, which is what checks.nixi actually is.
        rm -f calls/*; : > calls/push
        NAR_SIZE=567009328 bash sut/cachix-push.sh --proof nixi > big.log 2>&1 && rc=0 || rc=$?
        [ "$rc" = 0 ] || {
          echo "an unproofable result exited $rc; a package build is a CATEGORY," >&2
          echo "not a push failure, and counting it as one made this script exit 1" >&2
          echo "on every run forever while the caller discarded it" >&2
          cat big.log >&2
          exit 1
        }
        grep -q '0 pushed, 1 skipped (unproofable), 0 failed' big.log || {
          echo "the summary does not name the skip as unproofable:" >&2
          cat big.log >&2
          exit 1
        }
        echo "a result too large to be a proof is skipped, named, and not a failure"

        # ---- 3. and a real push failure is still loud ----
        rm -f calls/*; : > calls/push
        PUSH_FAILS=1 bash sut/cachix-push.sh --proof a > failed.log 2>&1 && rc=0 || rc=$?
        [ "$rc" != 0 ] || {
          echo "cachix push failed and the script exited 0 -- the exit status was" >&2
          echo "made meaningless in the other direction" >&2
          cat failed.log >&2
          exit 1
        }
        grep -q '0 pushed, 0 skipped (unproofable), 1 failed' failed.log || {
          echo "the summary does not separate a failure from a skip:" >&2
          cat failed.log >&2
          exit 1
        }
        echo "a push that actually fails still exits non-zero, and says so"

    # ---- 4. one evaluation per check, not three (#738) ----
    #
    # already-proven.sh must evaluate every check to learn its output path, and
    # `nix eval` INSTANTIATES -- the derivation is in the store before the cache
    # lookup happens. Discarding it made `nix build` evaluate the same attribute
    # again and `cachix-push.sh --proof` a third time. Measured 2026-09-17:
    # building checks.options by attribute 3m05s, by drvPath 1.3s, both already
    # built, both from a cold evaluation cache.
    rm -f calls/*; : > calls/build; : > calls/push
    bash sut/build-unless-proven.sh a b >/dev/null 2>&1
    grep -q 'drv-a[.]drv^' calls/build || {
      echo "the build ignored the drvPath already-proven.sh handed it, so nix" >&2
      echo "evaluates the attribute a second time (#738):" >&2
      cat calls/build >&2
      exit 1
    }
    if grep -q '[.]#checks' calls/build; then
      echo "the build still names an attribute although drvPaths were given:" >&2
      cat calls/build >&2
      exit 1
    fi
    echo "a slice builds by derivation, so nix does not evaluate it again"

    # And the push takes the outPath rather than deriving it a third time.
    grep -q 'out-a$' calls/push || {
      echo "the proof push did not receive the outPath from its caller:" >&2
      cat calls/push >&2
      exit 1
    }
    echo "the proof push takes the path it was given, and evaluates nothing"

    # ---- 5. an unknown drvPath falls back, and only for that check ----
    #
    # The refusal path emits both fields empty, and so does a check that would
    # not evaluate. Falling back to the attribute is the SAFE direction: it
    # builds rather than silently skipping, which is the failure this script had
    # in another form a day earlier.
    rm -f calls/*; : > calls/build
    NO_DRV="b" bash sut/build-unless-proven.sh a b >/dev/null 2>&1
    grep -q 'checks[.]x86_64-linux[.]b' calls/build || {
      echo "a check with no drvPath was not built by attribute; an empty field" >&2
      echo "must fall back rather than drop the check:" >&2
      cat calls/build >&2
      exit 1
    }
    grep -q 'drv-a[.]drv^' calls/build || {
      echo "the fallback took the whole slice with it; a known drvPath beside an" >&2
      echo "unknown one must still be used:" >&2
      cat calls/build >&2
      exit 1
    }
    echo "an empty drvPath falls back to the attribute, and only for that check"

    # ---- 6. a store path is refused as a check name ----
    #
    # #742 widened already-proven.sh's output to three tab-separated fields.
    # nightly.yml expanded a whole row unquoted into this script's arguments,
    # so one check became three and nix was asked to build
    # `checks.x86_64-linux./nix/store/...-nixi.drv`. Nix's error for that names
    # three attribute paths and never the caller, so it read as a broken flake.
    #
    # Refused by name here rather than diagnosed later, because the useful
    # sentence -- a caller passed the whole row -- is knowable only here.
    rm -f calls/*; : > calls/build
    if bash sut/build-unless-proven.sh a /nix/store/zzzz-a.drv >/dev/null 2>err; then
      echo "a store path was accepted as a check name; the nightly's unquoted" >&2
      echo "expansion of already-proven.sh's rows would go undiagnosed again" >&2
      exit 1
    fi
    grep -q 'store path, not a check name' err || {
      echo "refused, but not with the reason a reader needs:" >&2
      cat err >&2
      exit 1
    }
    [ ! -s calls/build ] || {
      echo "refused and built anyway:" >&2
      cat calls/build >&2
      exit 1
    }
    echo "a store path passed as a check name is refused, and nothing is built"

    # #747: evaluator diagnostics must survive without corrupting proof rows
    # or turning a failed evaluation into a cache proof.
    cat > stubs/nix <<'EOF'
    #!/usr/bin/env bash
    case "$1" in
      eval)
        echo evaluator-diagnostic >&2
        [ "$3" != '.#checks.x86_64-linux.broken' ] || exit 1
        printf '/nix/store/options /nix/store/options.drv'
        ;;
      path-info) exit 1 ;;
    esac
    EOF
    sed -i "1s|.*|#!$(command -v bash)|" stubs/nix
    chmod +x stubs/nix
    NIX_SHOW_STATS=0 bash "$alreadyProven" options > normal.rows 2> normal.err
    NIX_SHOW_STATS=1 bash "$alreadyProven" options > stats.rows 2> stats.err
    printf 'options\t/nix/store/options.drv\t/nix/store/options\n' > expected.rows
    cmp normal.rows expected.rows
    cmp stats.rows expected.rows
    if grep -q evaluator-diagnostic normal.err; then
      echo "evaluator diagnostics leaked without NIX_SHOW_STATS=1" >&2
      exit 1
    fi
    grep -q evaluator-diagnostic stats.err || {
      echo "NIX_SHOW_STATS=1 evaluator diagnostics were discarded" >&2
      exit 1
    }
    NIX_SHOW_STATS=1 bash "$alreadyProven" broken > broken.rows 2> broken.err
    printf 'broken\t\t\n' > expected.rows
    cmp broken.rows expected.rows
    grep -q evaluator-diagnostic broken.err
    grep -q 'does not evaluate here' broken.err
    echo "evaluator statistics survive without changing proof rows or failure fallback"

    # #1460: the checks are evaluated in parallel, and the first to start can be
    # the last to finish. Rows and messages still come back in argument order,
    # 12 of them so that a lexical sort of the worker files would be wrong too,
    # and a memory floor nothing can meet slows the loop rather than stalling it.
    cat > stubs/nix <<'EOF'
    #!/usr/bin/env bash
    case "$1" in
      eval)
        n=''${3##*.c}
        sleep "0.$(( 12 - n ))"
        printf '/nix/store/out-c%s /nix/store/drv-c%s.drv' "$n" "$n"
        ;;
      path-info) case "$4" in */out-c3|*/out-c10) exit 0 ;; *) exit 1 ;; esac ;;
    esac
    EOF
    sed -i "1s|.*|#!$(command -v bash)|" stubs/nix
    chmod +x stubs/nix
    args=()
    : > want.rows
    for n in 0 1 2 3 4 5 6 7 8 9 10 11; do
      args+=(".#checks.x86_64-linux.c$n")
      case $n in 3|10) ;; *) printf 'c%s\t/nix/store/drv-c%s.drv\t/nix/store/out-c%s\n' "$n" "$n" "$n" >> want.rows ;; esac
    done
    PROVEN_MIN_FREE_KB=999999999999 bash "$alreadyProven" "''${args[@]}" > par.rows 2> par.err
    cmp want.rows par.rows || {
      echo "parallel evaluation changed the rows or their order:" >&2
      cat par.rows >&2
      exit 1
    }
    [ "$(grep -o '^  c[0-9]*' par.err | tr -d ' ' | paste -sd' ')" = "c3 c10" ] || {
      echo "the proven messages are missing or out of order:" >&2
      cat par.err >&2
      exit 1
    }
    grep -q 'proven: 2   to build: 10' par.err
    echo "parallel evaluation keeps argument order, and an unmeetable memory floor does not stall it"

    # #2080: run the workflow's own steps against a private, stubbed store and cache.
    mkdir -p fixture/.github/scripts
    cp "$cachixPush" fixture/.github/scripts/cachix-push.sh
    cp "$vmHostSample" fixture/.github/scripts/vm-host-sample.sh
    # The host lock is tests/vm-host-free.nix's to prove; here it only runs the build (#2158).
    printf '%s\n' '#!/usr/bin/env bash' '[ "$1" = shared ] || exit 2' 'shift' 'exec "$@"' > fixture/.github/scripts/vm-host-free.sh
    REAL_MKFIFO=$(command -v mkfifo)
    export REAL_MKFIFO
    cat > fixture/install-workflow.py <<'PY'
    #!/usr/bin/env python3
    import json
    import os
    from pathlib import Path
    import re
    import subprocess
    import sys

    manifest = Path(os.environ["installManifest"])
    mapped = json.loads(manifest.read_text())
    names = ("install", "free-space", "installer-refusal")
    drvs = [mapped[name]["drvPath"] for name in names]
    outputs = [mapped[name]["output"] for name in names]
    rows = [dict(drvPath=drvs[i], outputs={"out": outputs[i]}) for i in (2, 0, 1)]
    selectors = [".#checks.x86_64-linux." + name for name in names]
    urls = [f"https://nixarchy.cachix.org/{Path(path).name.split('-')[0]}.narinfo" for path in outputs]
    calls = Path(os.environ["CALLS"])


    def record(kind, line):
        with (calls / kind).open("a") as log:
            print(line, file=log)


    def recorded(kind):
        path = calls / kind
        return path.read_text().splitlines() if path.exists() else []


    def stub(command, args):
        case = os.environ["FIXTURE_CASE"]
        if command == "mkfifo":
            if case == "sampler-diagnostic":
                return 1
            os.execv(os.environ["REAL_MKFIFO"], [command, *args])
        if command == "curl":
            url = args[-1]
            first = not recorded("curl")
            record("curl", url)
            timeout = next((args[i + 1] for i, arg in enumerate(args) if arg in ("--max-time", "-m")), None)
            assert timeout and 0 < float(timeout) <= 30, args
            if first and case == "http-404":
                print("404", end="")
            else:
                # A failed transport can report an HTTP code already received.
                print("200", end="")
                if first and case == "curl-timeout":
                    return 28
            return 0

        if command == "nix-store":
            attempt = len(recorded("eval"))
            gone = case == "persistent-loss" or (case == "dangling-root" and attempt == 1)
            if "--add-root" in args:
                link = Path(args[args.index("--add-root") + 1])
                assert link.name == "resolved-root" and not link.is_symlink(), args
                if case == "registration-error":
                    return 1
                link.symlink_to(str(manifest) + "-missing" if gone else args[-1])
                (calls / "manifest-root").write_text(f"{link} -> {args[-1]}\n")
                return 0
            if "--check-validity" in args:
                paths = args[1:]
                missing = [p for p in paths if p in (str(manifest), drvs[0])] if gone else []
                if case == "drv-disappears" and attempt == 1 and drvs[0] in paths:
                    missing = [drvs[0]]
                if missing and "--print-invalid" not in args:
                    return 1
                for path in missing:
                    print(path)
                return 0
            if "--references" in args:
                print(*drvs[1:] if case == "bad-references" else drvs, sep="\n")
                return 0
            if "--roots" in args:
                output_roots = recorded("output-roots")
                if case == "missing-output-root":
                    output_roots = output_roots[1:]
                elif case == "wrong-output-root" and output_roots:
                    output_roots[0] = output_roots[0].split(" -> ")[0] + " -> /nix/store/" + "7" * 32 + "-wrong"
                manifest_roots = [] if case == "missing-manifest-root" else recorded("manifest-root")
                for root in output_roots + manifest_roots:
                    if root.split(" -> ")[-1] in args:
                        print(root)
                return 0

        if command == "nix":
            action, *arguments = args
            if action == "eval":
                record("eval", json.dumps(arguments))
                assert ".#checks.x86_64-linux" in arguments and "--raw" in arguments, args
                projection = arguments[arguments.index("--apply") + 1]
                assert all(json.dumps(name) in projection for name in names), projection
                print(os.environ["collapsedManifest"] if case == "invalid-resolution" else manifest)
                return 0
            if action == "shell":
                assert arguments[:2] == ["--inputs-from", "."], args
                boundary = arguments.index("-c")
                tools, child = arguments[2:boundary], arguments[boundary + 1:]
                assert "nixpkgs#jq" in tools, args
                if Path(child[0]).name == "cachix-push.sh":
                    assert "nixpkgs#cachix" in tools and child[1] == "--proof", args
                    for entry in child[2:]:
                        record("proof", entry)
                os.execvp(child[0], child)
            if action == "run":
                assert arguments[:3] == ["--inputs-from", ".", "nixpkgs#curl"], args
                return stub("curl", arguments[arguments.index("--") + 1:])
            if action == "build":
                record("build", json.dumps(arguments))
                assert "--json" in arguments, args
                prefix = Path(arguments[arguments.index("--out-link") + 1])
                for index, row in enumerate(rows):
                    link = prefix if index == 0 else prefix.with_name(f"{prefix.name}-{index}")
                    output = row["outputs"]["out"]
                    link.symlink_to(output)
                    record("output-roots", f"{link} -> {output}")
                print("build child stderr", file=sys.stderr)
                if case == "partial-build":
                    print("[{", end="")
                    return 7
                print(json.dumps(rows))
                for name, drv in zip(names, drvs):
                    if case == "fail-" + name and drv + "^out" in arguments:
                        print(f"{name}: target failed", file=sys.stderr)
                        return 7
                return 0
            if action == "path-info":
                output = arguments[-1]
                assert output in outputs, args
                if case == "missing-local":
                    return 1
                if "--json" in arguments:
                    print(json.dumps([{"narSize": 1048577 if case == "large-nar" else 112}]))
                else:
                    print(output)
                    if "-r" in arguments and case == "closure":
                        print(drvs[0])
                return 0

        raise AssertionError((command, args))


    if Path(sys.argv[0]).name != "install-workflow.py":
        sys.exit(stub(Path(sys.argv[0]).name, sys.argv[1:]))

    import yaml

    steps = yaml.safe_load(Path(os.environ["installWorkflow"]).read_text())["jobs"]["install"]["steps"]
    gate = "needs.gate.outputs.relevant == 'true' && needs.gate.outputs.fork != 'true'"
    expected_steps = {
        "build": ("Install onto a blank disk, and into free space beside a neighbour", gate),
        "proof": ("Push the proof, so nobody has to prove it twice", gate),
        "cleanup": ("Clean up install proof roots", "always() && " + gate),
    }
    for kind, (name, condition) in expected_steps.items():
        matches = [step for step in steps if step.get("name") == name]
        assert len(matches) == 1 and matches[0].get("run"), f"missing or duplicate workflow step: {name}"
        step = matches[0]
        assert step["if"] == condition, (name, step["if"])
        Path(f"{kind}.bash").write_text(step["run"])
        subprocess.run(["bash", "-n", f"{kind}.bash"], check=True)

    build = Path("build.bash").read_text()
    for selector in selectors:
        literal = rf"(?<!\S){re.escape(selector)}(?!\S)"
        assert sum(len(re.findall(literal, step.get("run", ""))) for step in steps) == 1, selector
        assert any(line.strip() == selector for line in build.splitlines()), selector
    assert any(line.lstrip().startswith(".github/scripts/vm-host-sample.sh --quiet 1200 --label install-check --")
               for line in build.splitlines()), "install build stopped using the quiet sampler"


    def step(kind, env, status=0):
        result = subprocess.run(["bash", "--noprofile", "--norc", "-eo", "pipefail", f"{kind}.bash"],
                                env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=30)
        assert result.returncode == status, (env["FIXTURE_CASE"], kind, result.returncode, result.stdout)
        return result.stdout


    def build_case(case, status=0, attempts=1, target_build=True):
        global calls
        base = Path("cases", case).resolve()
        calls = base / "calls"
        calls.mkdir(parents=True)
        env = {"PATH": os.environ["PATH"], "GITHUB_JOB": "install", "FIXTURE_CASE": case,
               "installManifest": str(manifest), "collapsedManifest": os.environ["collapsedManifest"],
               "REAL_MKFIFO": os.environ["REAL_MKFIFO"], "CALLS": str(calls),
               "CACHIX_AUTH_TOKEN": "" if case == "no-token" else "fixture-token",
               "PUSH_FAILS": "1" if case == "push-fails" else "0"}
        for var, name in (("HOME", "home"), ("XDG_CONFIG_HOME", "config"), ("RUNNER_TEMP", "runner temp"),
                          ("TMPDIR", "tmp"), ("VM_HOST_PROC", "proc")):
            path = base / name
            path.mkdir()
            env[var] = str(path)
        for var, name in (("GITHUB_ENV", "env"), ("GITHUB_STEP_SUMMARY", "summary")):
            path = base / name
            path.touch()
            env[var] = str(path)

        log = step("build", env, status)
        evaluations = list(map(json.loads, recorded("eval")))
        assert len(evaluations) == attempts, (case, evaluations, log)
        assert "--no-eval-cache" not in evaluations[0], evaluations
        if attempts == 2:
            assert "--no-eval-cache" in evaluations[1], evaluations
            assert [arg for arg in evaluations[1] if arg != "--no-eval-cache"] == evaluations[0], evaluations
        builds = list(map(json.loads, recorded("build")))
        assert len(builds) == int(target_build), (case, builds, log)
        assignment = Path(env["GITHUB_ENV"]).read_text().splitlines()
        assert len(assignment) == 1 and assignment[0].startswith("INSTALL_PROOF_DIR="), assignment
        # Actions would import this assignment for the next step. Treat it as data.
        directory = Path(assignment[0].split("=", 1)[1])
        env["INSTALL_PROOF_DIR"] = str(directory)
        assert directory.parent == Path(env["RUNNER_TEMP"]), directory
        assert re.fullmatch(r"nixarchy-install-proof\.[a-zA-Z0-9]{6}", directory.name), directory
        assert directory.stat().st_mode & 0o777 == 0o700, directory
        if target_build:
            assert sorted(arg for arg in builds[0] if arg.endswith("^out")) == sorted(drv + "^out" for drv in drvs), builds
            assert not any(arg.startswith(".#") for arg in builds[0]), builds
            assert "build child stderr" in log, (case, log)
            data = (directory / "build.json").read_text()
            if case == "partial-build":
                assert data == "[{", data
            else:
                assert json.loads(data) == rows, (case, data)
            if case.startswith("fail-"):
                assert case[5:] + ": target failed" in log, (case, log)
        if status:
            assert "::error::" in log or target_build, (case, log)
            no_cache(case)
        Path(env["GITHUB_STEP_SUMMARY"]).write_text("")
        return env, directory, log


    def no_cache(case):
        assert not any(recorded(kind) for kind in ("proof", "push", "curl")), case


    def proof_case(env):
        evals = recorded("eval")
        log = step("proof", env)
        assert recorded("eval") == evals, (env["FIXTURE_CASE"], "proof re-evaluated a check")
        return log, Path(env["GITHUB_STEP_SUMMARY"]).read_text()


    def published(case, uploaded=True):
        assert sorted(recorded("proof")) == (sorted(f"{n}={p}" for n, p in zip(names, outputs)) if uploaded else []), case
        assert sorted(recorded("push")) == (sorted(f"PUSH {p}" for p in outputs) if uploaded else []), case
        assert sorted(recorded("curl")) == sorted(urls), (case, recorded("curl"))


    def mentions(line, name):
        return re.search(rf"(?<![\w-]){re.escape(name)}(?![\w-])", line)


    good, owned, _ = build_case("shuffled")
    log, _ = proof_case(good)
    published("shuffled")
    assert all(any(mentions(line, name) and "200" in line for line in log.splitlines()) for name in names), log

    _, _, log = build_case("sampler-diagnostic")
    assert "vm-host-quiet: diagnostics unavailable" in log, log

    for case in ("partial-build", *("fail-" + name for name in names)):
        build_case(case, status=7)
    for case in ("invalid-resolution", "registration-error", "missing-manifest-root", "bad-references"):
        build_case(case, status=1, target_build=False)
    for case in ("drv-disappears", "dangling-root"):
        build_case(case, attempts=2)
    build_case("persistent-loss", status=1, attempts=2, target_build=False)

    # Keep valid retention in the row tests, so only provenance can reject them.
    wrong_drv = "/nix/store/" + "7" * 32 + "-unexpected.drv"
    broken_rows = {
        "missing-record": rows[:2],
        "extra-record": [*rows, dict(rows[0], drvPath=wrong_drv)],
        "duplicate-derivation": [rows[0], rows[0], rows[2]],
        "null-output": [dict(rows[0], outputs={"out": None}), *rows[1:]],
        "swapped-outputs": [dict(rows[0], outputs=rows[1]["outputs"]), dict(rows[1], outputs=rows[0]["outputs"]), rows[2]],
        "unexpected-derivation": [dict(rows[0], drvPath=wrong_drv), *rows[1:]],
    }
    for case in (*broken_rows, "missing-json", "malformed-json", "missing-manifest", "collapsed-record",
                 "missing-output-root", "wrong-output-root"):
        env, directory, _ = build_case(case)
        evidence = directory / "build.json"
        root = directory / "resolved-root"
        if case in broken_rows:
            evidence.write_text(json.dumps(broken_rows[case]))
        elif case == "missing-json":
            evidence.unlink()
        elif case == "malformed-json":
            evidence.write_text("[{")
        elif case in ("missing-manifest", "collapsed-record"):
            root.unlink()
            if case == "collapsed-record":
                root.symlink_to(os.environ["collapsedManifest"])
        log, summary = proof_case(env)
        no_cache(case)
        assert "::warning::" in log and summary.strip(), (case, log, summary)

    for case in ("no-token", "push-fails", "http-404", "curl-timeout"):
        env, _, _ = build_case(case)
        log, summary = proof_case(env)
        published(case, uploaded=case != "no-token")
        if case in ("http-404", "curl-timeout"):
            name = names[urls.index(recorded("curl")[0])]
            error = r"404" if case == "http-404" else r"(?:transport|timeout|curl|28)"
            assert all(any(mentions(line, name) and re.search(error, line, re.I) for line in report.splitlines())
                       for report in (log, summary)), (case, log, summary)
        elif case == "no-token":
            assert all(all(mentions(report, name) for name in names) and re.search(r"token|credential", report, re.I)
                       for report in (log, summary)), (case, log, summary)
        else:
            assert all(all(f"pushing the proof of {name} failed" in report for name in names)
                       for report in (log, summary)), (case, log, summary)

    for case, diagnostic in (("missing-local", "has no built result"), ("closure", "2 paths"),
                             ("large-nar", "1048577 bytes")):
        env, _, _ = build_case(case)
        result = subprocess.run(["bash", ".github/scripts/cachix-push.sh", "--proof", f"install={outputs[0]}"],
                                env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, check=True)
        assert len(recorded("eval")) == 1, (case, recorded("eval"))
        no_cache(case)
        assert "install" in result.stdout and diagnostic in result.stdout, (case, result.stdout)

    runner = Path(good["RUNNER_TEMP"])
    outside = runner.parent / "nixarchy-install-proof.ABC123"
    outside.mkdir()
    unowned = runner / "unowned"
    unowned.mkdir()
    linked = runner / "nixarchy-install-proof.DEF456"
    linked.symlink_to(outside, target_is_directory=True)
    step("cleanup", {key: value for key, value in good.items() if key != "INSTALL_PROOF_DIR"})
    for path in (outside, linked, unowned):
        step("cleanup", dict(good, INSTALL_PROOF_DIR=str(path)))
        assert path.is_dir(), path
    step("cleanup", good)
    assert not owned.exists() and all(p.is_dir() for p in (outside, linked, unowned)), owned
    print("install proof workflow validates the complete build, retained roots and cache readback")
    PY
    sed -i "1s|.*|#!$(command -v python3)|" fixture/install-workflow.py
    chmod +x fixture/install-workflow.py fixture/.github/scripts/*.sh
    sed -i "1s|.*|#!$(command -v bash)|" fixture/.github/scripts/*.sh
    rm stubs/nix
    for stub in nix nix-store curl mkfifo; do ln -s ../fixture/install-workflow.py "stubs/$stub"; done
    (cd fixture && python3 install-workflow.py)

        touch $out
  ''
