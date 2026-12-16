{ pkgs, ... }:
# #2300: a VM check waits for a condition (tests/readiness.py) or says why it
# sleeps. A `sleep(` with no `# why:` on its line or the line above is bare;
# data/sleep-allowance.nix holds each file's count, and both directions fail,
# so the allowance can only shrink.
let
  src = pkgs.lib.fileset.toSource {
    root = ./.;
    fileset = pkgs.lib.fileset.fileFilter (f: f.hasExt "nix" || f.hasExt "py") ./.;
  };
  allowance = pkgs.writeText "sleep-allowance.json" (
    builtins.toJSON (import ../data/sleep-allowance.nix)
  );
  scan = pkgs.writeText "sleep-reasons.py" ''
    import json, os, re, sys

    allow = json.load(open(sys.argv[1]))
    root = sys.argv[2]
    bare_sleep = re.compile(r"\bsleep\(")
    files = sorted(f for f in os.listdir(root) if f.endswith((".nix", ".py")))
    if len(files) < 50:
        sys.exit(f"only {len(files)} .nix and .py files under tests/, so nothing was scanned")
    fails = []
    total = 0
    for name in files:
        lines = open(os.path.join(root, name), encoding="utf-8").read().split("\n")
        bare = [
            (i + 1, line.strip())
            for i, line in enumerate(lines)
            if bare_sleep.search(line)
            and "# why:" not in line
            and not (i > 0 and "# why:" in lines[i - 1])
        ]
        total += len(bare)
        want = allow.get(name, 0)
        if len(bare) > want:
            fails.append(
                f"tests/{name}: {len(bare)} bare sleeps, allowance {want}. Wait with ready() or"
                " ready_absent(), or put a # why: reason on the line or the line above\n"
                + "\n".join(f"  {n}: {text}" for n, text in bare)
            )
        elif len(bare) < want:
            fails.append(
                f"tests/{name}: {len(bare)} bare sleeps, allowance {want}:"
                f" lower it to {len(bare)} in data/sleep-allowance.nix"
            )
    for name in sorted(set(allow) - set(files)):
        fails.append(f"data/sleep-allowance.nix lists {name}, which is not in tests/")
    if fails:
        sys.exit("\n".join(fails))
    print(f"sleep reasons: {len(files)} files, {total} bare sleeps, each within its allowance")
  '';
in
pkgs.runCommand "nixarchy-sleep-reasons" { nativeBuildInputs = [ pkgs.python3 ]; } ''
  python3 -I ${scan} ${allowance} ${src}
  touch $out
''
