#!/usr/bin/env python3
"""Every always-loaded instruction file fits whole in every agent tool (#2302).

agy truncates each rule file at 24,000 bytes and Codex reads at most 32 KiB of
AGENTS.md root-to-launch-directory combined, both without a warning. So:

1. no AGENTS.md is over 22,000 bytes;
2. every AGENTS.md has a sibling CLAUDE.md symlink resolving to it (#836);
3. the root carries the chain line, which is how Codex and agy reach a
   folder's AGENTS.md at all;
4. every chain, the root and each AGENTS.md above a register, stays within
   32,768 bytes.

Usage: register-size.py ROOT [--only PATH] | register-size.py --selftest
"""
import os
import sys
import tempfile
from pathlib import Path

CAP = 22_000
CHAIN = 32_768
CHAIN_LINE = "Before editing under a folder, read every `AGENTS.md` from the root down to it."
SKIP = {".git", "intent", "spec", "plan", "result"}


def registers(root):
    found = []
    for d, dirs, files in os.walk(root):
        dirs[:] = sorted(x for x in dirs if x not in SKIP and not x.startswith("result"))
        if "AGENTS.md" in files:
            found.append(Path(d) / "AGENTS.md")
    return found


def validate(root, only=None):
    root = Path(root)
    top = root / "AGENTS.md"
    regs = registers(root)
    sizes = {p: p.stat().st_size for p in regs}
    errors = []
    if only is not None:
        if root / only not in regs:
            return [f"{only}: no such register"]
        regs = [p for p in regs if p == root / only or p == top]
    for p in regs:
        rel = p.relative_to(root)
        if sizes[p] > CAP:
            errors.append(f"{rel}: {sizes[p]} bytes, over the {CAP}-byte cap")
        link = p.parent / "CLAUDE.md"
        if not link.is_symlink():
            what = "missing" if not link.exists() else "not a symlink"
            errors.append(f"{rel.parent / 'CLAUDE.md'} is {what}; it must be a symlink to AGENTS.md (#836)")
        elif link.resolve() != p.resolve():
            errors.append(f"{rel.parent / 'CLAUDE.md'} does not resolve to {rel}")
    if top.exists():
        if CHAIN_LINE not in top.read_text(encoding="utf-8"):
            errors.append("AGENTS.md: the chain line is missing: " + CHAIN_LINE)
        for p in regs:
            chain = [q for q in sizes if q.parent == p.parent or q.parent in p.parent.parents]
            total = sum(sizes[q] for q in chain)
            if p != top and total > CHAIN:
                names = " + ".join(str(q.relative_to(root)) for q in sorted(chain, key=lambda q: len(q.parts)))
                errors.append(f"{names}: {total} bytes together, over Codex's {CHAIN}-byte budget")
    else:
        errors.append("AGENTS.md: the root register is missing")
    return errors


def tree(base, root_bytes=1000, extra=None):
    base.mkdir(parents=True)
    (base / "AGENTS.md").write_text(CHAIN_LINE + "\n" + "x" * root_bytes)
    (base / "CLAUDE.md").symlink_to("AGENTS.md")
    for rel, n in (extra or {"tests": 1000}).items():
        (base / rel).mkdir(parents=True)
        (base / rel / "AGENTS.md").write_text("y" * n)
        (base / rel / "CLAUDE.md").symlink_to("AGENTS.md")
    return base


CASES = [
    ("a 22,001-byte register", "over the 22000-byte cap",
     lambda b: tree(b, extra={"tests": CAP + 1})),
    ("a copied CLAUDE.md", "not a symlink",
     lambda b: (tree(b), (b / "tests/CLAUDE.md").unlink(), (b / "tests/CLAUDE.md").write_text("y"))),
    ("a missing CLAUDE.md", "is missing",
     lambda b: (tree(b), (b / "tests/CLAUDE.md").unlink())),
    ("a root without the chain line", "chain line is missing",
     lambda b: (tree(b), (b / "AGENTS.md").write_text("x"))),
    ("a root and a register over 32,768 together", "together",
     lambda b: tree(b, root_bytes=19_000, extra={"tests": 16_000})),
    ("a three-level chain over 32,768 together", "tests/vm/AGENTS.md: 3",
     lambda b: tree(b, root_bytes=15_000, extra={"tests": 10_000, "tests/vm": 10_000})),
]


def self_test():
    with tempfile.TemporaryDirectory() as tmp:
        good = tree(Path(tmp) / "good")
        errors = validate(good)
        assert not errors, f"the valid fixture was refused: {errors}"
        print("PASS register-size: the valid fixture passes")
        for i, (label, expect, make) in enumerate(CASES):
            base = Path(tmp) / f"case{i}"
            make(base)
            errors = validate(base)
            assert any(expect in e for e in errors), f"{label}: expected '{expect}', got {errors}"
            print(f"PASS register-size: refuses {label}")
        errors = validate(good, "nowhere/AGENTS.md")
        assert any("no such register" in e for e in errors), f"--only on a missing path: got {errors}"
        print("PASS register-size: refuses --only on a register that does not exist")


def main(argv):
    if argv == ["--selftest"]:
        self_test()
        return 0
    self_test()
    root = argv[0]
    only = argv[2] if len(argv) == 3 and argv[1] == "--only" else None
    errors = validate(root, only)
    for e in errors:
        print(f"register-size: {e}", file=sys.stderr)
    if errors:
        return 1
    print(f"register-size: {len(registers(Path(root)))} registers, each whole in every agent tool")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
