#!/usr/bin/env python3
"""Fixtures for the upstreamFile / upstreamMissing row gate (#2155).

check-skill-parity.py and check-menu-actions.py apply a gated row only where
the source tree has (upstreamFile) or lacks (upstreamMissing) a path, because
is-quattro is true for the tag and edge's pins alike. Each case below runs the
real checker against a small tree, with and without the marker file.

Usage: ledger-gate-fixtures.py skill-parity <check-skill-parity.py>
       ledger-gate-fixtures.py menu-actions <check-menu-actions.py> <check-bin-ledger.py>
"""
import json
import os
import subprocess
import sys
import tempfile

failed = []


def run(*args):
    return subprocess.run([sys.executable, "-B", *args], capture_output=True, text=True)


def expect(name, result, ok, needle=""):
    said = result.stdout + result.stderr
    if (result.returncode == 0) == ok and needle in said:
        print(f"PASS {name}")
    else:
        failed.append(name)
        print(f"FAIL {name}: exit {result.returncode}, wanted {'0' if ok else 'non-zero'}"
              f"{f' and {needle!r}' if needle else ''}\n{said}")


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(text)


def skill_parity(script):
    def tree(root, marker):
        lines = []
        for i in range(15):
            lines += [f"## Heading {i}", f"body {i}", ""]
        lines += ["## Variant", "layout A" if marker else "layout B", ""]
        if marker:
            lines += ["## Only", "only with the marker", ""]
        lines += ["## Command Groups", "| Group | Purpose |", "|---|---|"]
        lines += [f"| `omarchy g{chr(97 + i)}` | group {i} |" for i in range(10)]
        write(f"{root}/default/agents/skills/omarchy/SKILL.md", "\n".join(lines) + "\n")
        if marker:
            write(f"{root}/bin/marker", "")

    def digests(root, skill):
        write(f"{tmp}/report.nix", '{\n  "x" = {\n    class = "omitted";\n  };\n}\n')
        report = run(script, "--report", "--upstream", root, "--skill", skill,
                     "--manifest", f"{tmp}/report.nix")
        assert report.returncode == 0, report.stderr
        return {line.split('" -- ')[0][1:]: line.rsplit('"', 2)[1]
                for line in report.stdout.splitlines()}

    def row(key, digest, gate="", variant=""):
        key = f"{key}@{variant}" if variant else key
        return f'  "{key}" = {{\n{gate}    class = "preserved";\n    upstream = "{digest}";\n    anchor = "anchor";\n  }};\n'

    with tempfile.TemporaryDirectory() as tmp:
        skill = f"{tmp}/skill"
        write(f"{skill}/SKILL.md", "anchor\n" + "\n".join(f"## Heading {i}" for i in range(15))
              + "\n## Variant\n## Only\n## Command Groups\n")
        tree(f"{tmp}/with", True)
        tree(f"{tmp}/without", False)
        new, old = digests(f"{tmp}/with", skill), digests(f"{tmp}/without", skill)
        file_gate = '    upstreamFile = "bin/marker";\n'
        missing_gate = '    upstreamMissing = "bin/marker";\n'

        def manifest(name, variant_b_gate=missing_gate, only_gate=file_gate, variant_a_gate=file_gate):
            text = "{\n" + "".join(row(k, d) for k, d in sorted(old.items()) if k != "## Variant")
            text += row("## Variant", new["## Variant"], variant_a_gate, "a")
            text += row("## Variant", old["## Variant"], variant_b_gate, "b")
            text += row("## Only", new["## Only"], only_gate) + "}\n"
            write(f"{tmp}/{name}.nix", text)
            return f"{tmp}/{name}.nix"

        def check(upstream, path):
            return run(script, "--edge", "--upstream", f"{tmp}/{upstream}", "--skill", skill,
                       "--manifest", path)

        good = manifest("good")
        expect("skill-parity: upstreamFile rows hold where the file ships", check("with", good), True)
        expect("skill-parity: upstreamMissing rows hold where it does not", check("without", good), True)
        expect("skill-parity: an ungated row for a section the tree lacks is stale",
               check("without", manifest("ungated", only_gate="")), False, "stale: ")
        expect("skill-parity: two variants of one section may not both apply",
               check("with", manifest("both", variant_b_gate=file_gate)), False, "more than one row applies")
        expect("skill-parity: some variant must apply where upstream has the section",
               check("without", manifest("neither", variant_b_gate=file_gate)), False, "no variant applies")
        expect("skill-parity: a variant row must carry a gate",
               check("with", manifest("ungated-variant", variant_b_gate="")), False, "needs upstreamFile or upstreamMissing")
        expect("skill-parity: a gate path must stay inside the tree",
               check("with", manifest("escape", only_gate='    upstreamFile = "../marker";\n')),
               False, "relative source path")


def menu_actions(script, ledger):
    with tempfile.TemporaryDirectory() as tmp:
        menu = {f"row.{i}": {"action": "true"} for i in range(300)}
        menu["row.danger"] = {"action": "omarchy-danger"}
        write(f"{tmp}/menu.jsonc", json.dumps(menu))
        write(f"{tmp}/bin/omarchy-danger", "#!/bin/bash\npacman -S thing\n")
        write(f"{tmp}/with/bin/marker", "")
        os.makedirs(f"{tmp}/without")

        def check(upstream, entries):
            write(f"{tmp}/entries.json", json.dumps(entries))
            args = ["--menu", f"{tmp}/menu.jsonc", "--bin", f"{tmp}/bin", "--ledger-script", ledger,
                    "--entries", f"{tmp}/entries.json"]
            if upstream:
                args += ["--upstream", f"{tmp}/{upstream}"]
            return run(script, *args)

        gated = {"row.danger": {"reason": "fixture", "upstreamFile": "bin/marker"}}
        expect("menu-actions: an upstreamFile entry holds where the file ships",
               check("with", gated), True)
        expect("menu-actions: and does not where it is missing",
               check("without", gated), False, "row.danger reaches")
        missing = {"row.danger": "fixture", "row.1": {"reason": "fixture", "upstreamMissing": "bin/marker"}}
        expect("menu-actions: an upstreamMissing entry is skipped where the file ships",
               check("with", missing), True)
        expect("menu-actions: and read where it is missing (here, stale)",
               check("without", missing), False, "entry for row.1, which reaches no hazard: stale")
        # A compiled program is read from its source, one subcommand at a time.
        write(f"{tmp}/with/cmd/omarchy-theme/main.go",
              'var m = map[string]cmdFunc{\n\t"set-a": cmdA,\n\t"set-b": cmdB,\n}\n'
              'func cmdA() {\n\texec.Command("omarchy-danger")\n}\n\nfunc cmdB() {\n}\n')
        write(f"{tmp}/bin/omarchy-safe", "#!/bin/bash\nexec omarchy-theme-core set-b\n")
        only = {"row.danger": "fixture"}
        menu["row.2"] = {"action": "omarchy-safe"}
        write(f"{tmp}/menu.jsonc", json.dumps(menu))
        expect("menu-actions: a subcommand that starts nothing is no hazard", check("with", only), True)
        write(f"{tmp}/bin/omarchy-safe", "#!/bin/bash\nexec omarchy-theme-core set-a\n")
        expect("menu-actions: a subcommand that starts one is", check("with", only), False, "row.2 reaches omarchy-danger")
        expect("menu-actions: a gate needs --upstream", check("", gated), False, "needs --upstream")


if __name__ == "__main__":
    if sys.argv[1] == "skill-parity":
        skill_parity(sys.argv[2])
    else:
        menu_actions(sys.argv[2], sys.argv[3])
    if failed:
        sys.exit(f"{len(failed)} gate fixture(s) failed")
