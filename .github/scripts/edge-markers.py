#!/usr/bin/env python3
"""Ledger rows whose `edge = "only"` marker has done its job (#2402).

The marker means one of main's and edge's Omarchy may lack the row's subject,
so its check reports a missing one and does not fail. Prints one line per row:

  marker<TAB>ledger<TAB>key   both sources have the subject: drop the marker
  dead<TAB>ledger<TAB>key     neither has it: delete the row

A row only one source has is right and is not printed. --fix drops the markers;
run `nix fmt` after it. A dead row is deleted by hand, with its comment.

Usage: edge-markers.py [--fix] DATA_DIR MAIN_SOURCE EDGE_SOURCE
"""

import pathlib
import re
import sys

ROW = re.compile(r'^  (?:"(?P<q>[^"\n]+)"|(?P<b>[\w-]+)) = \{\n(?P<body>.*?)^  \};\n', re.S | re.M)
# Four spaces: the row's own marker, not one nested in it (vm.swappiness).
MARK = re.compile(r'^    edge = "only";\n', re.M)
MENU = "default/omarchy/omarchy-menu.jsonc"


def source(root):
    """What one Omarchy source ships, by kind. Dies on a source it cannot see."""
    root = pathlib.Path(root)
    menu = root / MENU
    lists = sorted((root / "install").glob("*.packages"))
    skills = [p for p in root.rglob("SKILL.md") if p.parent.name == "omarchy"]
    for what, seen in (
        ("bin", (root / "bin").is_dir()),
        ("migrations", any((root / "migrations").glob("*.sh"))),
        ("menu", menu.is_file()),
        ("package lists", lists),
        ("skill", skills),
    ):
        if not seen:
            sys.exit(f"edge-markers: {root} has no {what}")
    names = {re.sub(r"#.*", "", line).strip() for p in lists for line in p.read_text().splitlines()}
    return root, menu.read_text(), names, "\n".join(p.read_text() for p in skills)


def has(ledger, key, body, src):
    root, menu, packages, skill = src
    if ledger in ("bin-ledger", "user-migration-commands"):
        return (root / "bin" / key).exists()
    if ledger == "etc-overlay":
        return (root / "etc" / key).exists() or (root / "default" / key).exists()
    if ledger == "user-migrations":
        return (root / "migrations" / f"{key}.sh").exists()
    if ledger == "omarchy-packages":
        return key in packages
    if ledger == "mise-allow":
        return (root / key.removeprefix("tree/")).exists()
    if ledger == "skill-parity" and key.startswith("group: "):
        return f"| `{key.removeprefix('group: ')}" in skill
    if ledger in ("menu-actions", "menu-exceptions"):
        return f'"{key}"' in menu
    if ledger == "apps":
        ident = re.search(r'^    menuId = "([^"]+)";', body, re.M)
        if ident:
            return f'"{ident[1]}"' in menu
    sys.exit(f"edge-markers: no way to look up {key!r} in data/{ledger}.nix")


def main(argv):
    fix = argv[:1] == ["--fix"]
    if len(argv) != 3 + fix:
        sys.exit(__doc__)
    data, *roots = argv[fix:]
    sources = [source(r) for r in roots]
    seen = 0
    for path in sorted(pathlib.Path(data).glob("*.nix")):
        text = path.read_text()
        marked = [m for m in ROW.finditer(text) if MARK.search(m["body"])]
        if len(marked) != len(MARK.findall(text)):
            sys.exit(f"edge-markers: {path} has a marked row this cannot read")
        seen += 1
        for m in reversed(marked):
            key = m["q"] or m["b"]
            found = sum(has(path.stem, key, m["body"], s) for s in sources)
            if found == 1:
                continue
            print("marker" if found else "dead", path.stem, key, sep="\t")
            if found and fix:
                row = MARK.sub("", m[0])
                if path.stem == "menu-actions":
                    # Its checker wants a bare reason once there is no marker.
                    row = re.sub(r" = \{\n    reason = (.*);\n  \};\n$", r" = \1;\n", row, flags=re.S)
                text = text[: m.start()] + row + text[m.end() :]
        if fix:
            path.write_text(text)
    if not seen:
        sys.exit(f"edge-markers: no ledgers in {data}")


main(sys.argv[1:])
