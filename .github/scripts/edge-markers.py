#!/usr/bin/env python3
"""Ledger rows whose `edge = "only"` marker has done its job (#2402).

The marker means one of main's and edge's Omarchy may not need the row, so its
check reports that and does not fail. Prints one line per row:

  marker<TAB>ledger<TAB>key   both sources need the row: drop the marker
  dead<TAB>ledger<TAB>key     neither does: delete the row

A row only one source needs is right and is not printed. --fix drops the
markers; run `nix fmt` after it. A dead row is deleted by hand, with its
comment.

"Needs" is the question that ledger's own check asks, which for a migration is
not whether the script exists: tests/user-migrations-ledger.nix. If the two
drift, that check fails on the row this dropped a marker from.

Usage: edge-markers.py [--fix] DATA_DIR MAIN_SOURCE EDGE_SOURCE
"""

import json
import pathlib
import re
import sys

LEDGERS = (
    "apps bin-ledger etc-overlay menu-actions menu-exceptions mise-allow "
    "omarchy-packages skill-parity user-migration-commands user-migrations"
).split()
ROW = re.compile(r'^  (?:"(?P<q>[^"\n]+)"|(?P<b>[\w-]+)) = \{\n(?P<body>.*?)^  \};\n', re.S | re.M)
# Four spaces: the row's own marker, not one nested in it (vm.swappiness).
MARK = re.compile(r'^    edge = "only";(?: *#[^\n]*)?\n', re.M)
# The same marker in any other shape, so that one is refused and not skipped.
ANY = re.compile(r'^ {0,4}(?! )[^#\n]*\bedge\s*=\s*"only"', re.M)
USER_FILES = re.compile(r"HOME|XDG_CONFIG|\.config|shell\.json|~/")


def die(message):
    sys.exit(f"edge-markers: {message}")


def read(path):
    return path.read_text(encoding="utf-8", errors="replace")


def needed(root, follow):
    """The keys one Omarchy source needs, by ledger."""
    menu = root / "default/omarchy/omarchy-menu.jsonc"
    skill = root / "default/agents/skills/omarchy/SKILL.md"
    scripts = {p.stem: read(p) for p in root.glob("migrations/*.sh")}
    lists = [read(p) for p in root.glob("install/*.packages")]
    bins = {p.name: p for p in root.glob("bin/*") if p.is_file()}
    if not (menu.is_file() and skill.is_file() and scripts and lists and bins):
        die(f"{root} is not an Omarchy source this can read")

    rows = re.sub(r"^\s*//.*$", "", read(menu), flags=re.M)
    rows = set(json.loads(re.sub(r",(\s*[}\]])", r"\1", rows)))
    text = read(skill)
    ids = {i for i, s in scripts.items() if USER_FILES.search(s)}
    commands = set()
    for ident in scripts.keys() - ids:
        for word in set(re.findall(r"omarchy-[a-z0-9-]+", scripts[ident])):
            if word in bins and USER_FILES.search(read(bins[word])):
                commands.add(word)
                if word in follow:
                    ids.add(ident)
    return {
        "apps": rows,
        "bin-ledger": set(bins),
        "etc-overlay": {str(p.relative_to(root / "etc")) for p in root.glob("etc/**/*") if p.is_file()},
        "menu-actions": rows,
        "menu-exceptions": rows,
        "mise-allow": {f"tree/{p.relative_to(root)}" for p in root.rglob("*") if p.is_file()},
        "omarchy-packages": {re.sub(r"#.*", "", line).strip() for t in lists for line in t.splitlines()},
        "skill-parity": {line.strip() for line in text.splitlines() if line.startswith("#")}
        | {f"group: {g}" for g in re.findall(r"^\| `(omarchy [^`]+)`", text, re.M)},
        "user-migration-commands": commands,
        "user-migrations": ids,
    }


def main(argv):
    fix = argv[:1] == ["--fix"]
    if len(argv) != 3 + fix:
        sys.exit(__doc__)
    data, *roots = map(pathlib.Path, argv[fix:])
    texts = {}
    for name in LEDGERS:
        path = data / f"{name}.nix"
        if not path.is_file():
            die(f"no {path}")
        texts[name] = read(path)
    follow = {
        m["q"] or m["b"]
        for m in ROW.finditer(texts["user-migration-commands"])
        if re.search(r"^    follow = true;", m["body"], re.M)
    }
    sources = [needed(r, follow) for r in roots]

    for name, text in texts.items():
        marked = [m for m in ROW.finditer(text) if MARK.search(m["body"])]
        if len(marked) != len(ANY.findall(text)):
            die(f"{data / name}.nix has a marked row this cannot read")
        for m in reversed(marked):
            key = m["q"] or m["b"]
            ident = key
            if name == "apps":
                found = re.search(r'^    menuId = "([^"]+)";', m["body"], re.M)
                ident = found[1] if found else die(f"app {key} has no menuId")
            count = sum(ident in s[name] for s in sources)
            if count == 1:
                continue
            print("marker" if count else "dead", name, key, sep="\t")
            if count and fix:
                row = MARK.sub("", m[0])
                if name == "menu-actions":
                    # Its checker wants a bare reason once there is no marker.
                    row, n = re.subn(r" = \{\n    reason =\s(.*);\n  \};\n$", r" = \1;\n", row, flags=re.S)
                    if n != 1:
                        die(f"cannot rewrite {key} in menu-actions.nix")
                texts[name] = texts[name][: m.start()] + row + texts[name][m.end() :]
    if fix:
        for name, text in texts.items():
            (data / f"{name}.nix").write_text(text, encoding="utf-8")


main(sys.argv[1:])
