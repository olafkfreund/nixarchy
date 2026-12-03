{ pkgs }:

let
  check =
    pkgs.writers.writePython3 "edge-promotion-check" { libraries = [ pkgs.python3Packages.pyyaml ]; }
      ''
        import json
        import os
        import pathlib
        import subprocess
        import sys
        import tempfile
        import yaml

        jobs = yaml.safe_load(pathlib.Path(sys.argv[1]).read_text())["jobs"]
        publish = jobs.get("publish-promotion")
        if not publish:
            sys.exit("FAILED: promotion artifact job is missing")

        required_needs = {"prepare", "verify", "report"}
        if not required_needs.issubset(set(publish.get("needs", []))):
            sys.exit("FAILED: publication must wait for prepare, verify and report")

        required_guard = {
            "needs.report.result == 'success'",
            "needs.verify.outputs.promoted == 'true'",
            "needs.prepare.outputs.skip != 'true'",
            "inputs.dry_run != true",
            "github.ref == 'refs/heads/main'",
        }
        guard = publish.get("if", "").strip().lstrip("$").strip("{} ")
        conditions = [part.strip() for part in guard.split("&&")]
        if set(conditions) != required_guard or len(conditions) != len(required_guard):
            sys.exit("FAILED: publication guard permits an unverified promotion")

        steps = publish.get("steps", [])
        uploads = [
            step for step in steps
            if step.get("uses", "").startswith("actions/upload-artifact@")
        ]
        if len(uploads) != 1 or uploads[0]["with"].get("name") != "edge-promotion":
            sys.exit("FAILED: expected one edge-promotion artifact upload")
        if not any(
            "candidate_sha" in step.get("run", "")
            and "run_attempt" in step.get("run", "")
            for step in steps
        ):
            sys.exit("FAILED: artifact must contain the candidate SHA and run attempt")
        attribute = ".#checks.x86_64-linux.microvm-work-slots.drvPath"
        output = "work_slots_drv"
        stable = jobs["main-pin"]
        stable_build = next(s for s in stable["steps"] if s.get("id") == "build")
        handoff = chr(36) + "{{ steps.build.outputs.work_slots_drv }}"
        if (
            stable["outputs"].get(output) != handoff
            or 'n != "microvm-work-slots"' not in stable_build["run"]
            or attribute not in stable_build["run"]
            or 'failed="$failed microvm-work-slots"' not in stable_build["run"]
        ):
            sys.exit("FAILED: main-pin must report work-slots without booting it")

        verify = jobs["verify"]
        vms = next(step for step in verify["steps"] if step.get("id") == "vms")
        promote = next(s for s in verify["steps"] if s.get("id") == "promote")
        stable_env = chr(36) + "{{ needs.main-pin.outputs.work_slots_drv }}"
        if (
            "main-pin" not in verify["needs"]
            or "self-hosted" not in verify["runs-on"]
            or verify.get("continue-on-error")
            or vms.get("continue-on-error")
            or vms["env"].get("STABLE_WORK_SLOTS_DRV") != stable_env
            or "microvm-work-slots; do" not in vms["run"]
            or "&& ! host_free" not in vms["run"]
            or "build=(.github/scripts/edge-work-slots.sh)" not in vms["run"]
            or "vm-host-sample.sh" not in vms["run"]
            or 'failed="$failed $c"' not in vms["run"]
            or "steps.vms.outputs.failed" not in verify["outputs"]["failed"]
            or "steps.vms.outcome == 'success'" not in promote["if"]
        ):
            sys.exit("FAILED: self-hosted work-slots must gate promotion")

        with tempfile.TemporaryDirectory() as temp:
            root = pathlib.Path(temp)
            ledger = root / "calls.jsonl"
            fake_nix = root / "nix"
            fake_nix.write_text(
                f"#!{sys.executable}\n"
                "import json, os, sys\n"
                "from pathlib import Path\n"
                "with Path(os.environ['NIX_CALLS']).open('a') as stream:\n"
                "    stream.write(json.dumps(sys.argv[1:]) + '\\n')\n"
                "if sys.argv[1] == 'eval':\n"
                "    print(os.environ['CANDIDATE_DRV'])\n"
                "    sys.exit(int(os.environ['EVAL_STATUS']))\n"
                "sys.exit(int(os.environ['BUILD_STATUS']))\n"
            )
            fake_nix.chmod(0o755)
            env = dict(os.environ, PATH=f"{root}:{os.environ['PATH']}")
            env["NIX_CALLS"] = str(ledger)
            suffix = "-nixarchy-microvm-work-slots.drv"
            drv = "/nix/store/" + "a" * 32 + suffix
            different = "/nix/store/" + "b" * 32 + suffix
            eval_call = ["eval", "--raw", attribute]
            build_call = [
                "build", "--no-link", drv + "^out", "--print-build-logs",
                "--log-format", "raw-with-logs",
            ]

            def run_case(name, stable, candidate, eval_status, build_status,
                         expected_status, expected_calls):
                ledger.write_text("")
                result = subprocess.run(
                    ["bash", sys.argv[2]],
                    env=dict(
                        env, STABLE_WORK_SLOTS_DRV=stable, CANDIDATE_DRV=candidate,
                        EVAL_STATUS=str(eval_status), BUILD_STATUS=str(build_status),
                    ),
                    capture_output=True, text=True, check=False,
                )
                calls = [json.loads(line) for line in ledger.read_text().splitlines()]
                if result.returncode != expected_status or calls != expected_calls:
                    sys.exit(
                        f"FAILED: work-slots {name}: "
                        f"exit {result.returncode}, calls {calls!r}"
                    )

            run_case("equal", drv, drv, 0, 0, 0, [eval_call, build_call])
            run_case("missing stable", "", drv, 0, 0, 1, [])
            run_case("failed evaluation", drv, drv, 23, 0, 23, [eval_call])
            run_case("mismatched derivation", drv, different, 0, 0, 1, [eval_call])
            run_case("failed build", drv, drv, 0, 17, 17, [eval_call, build_call])
        print("edge-promotion: guard and artifact pass")
      '';
in
pkgs.runCommand "nixarchy-edge-promotion" { nativeBuildInputs = [ pkgs.bash ]; } ''
  ${check} ${../.github/workflows/omarchy-edge.yml} ${../.github/scripts/edge-work-slots.sh}
  touch "$out"
''
