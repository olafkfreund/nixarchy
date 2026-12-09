"""checks.contribute-skill: the contributor skill points only at things that exist (#2194).

The skill is an index into AGENTS.md and the tree, so its failure mode is drift: a section
renamed, a file moved, a template field dropped, a router that no longer reaches a guide.
Each fixture below breaks one of those and must be refused; the real tree must then pass.
"""

import os
import re
import shutil
import sys
import tempfile
from pathlib import Path

SKILL = Path(".agents/skills/nixarchy-contribute")
LINK = Path(".claude/skills/nixarchy-contribute")
LINK_TARGET = "../../.agents/skills/nixarchy-contribute"
MAX_LINES = 160
# Each needs a route from SKILL.md; deleting one with its route must still be refused.
REQUIRED = ["workflow.md", "testing.md", "environment.md", "agents.md", "feedback.md",
            "lessons.md", "templates/intent.md", "templates/spec.md", "templates/plan.md"]
TEMPLATE_KEYS = {
    "intent.md": {"status", "issue", "author"},
    "spec.md": {"status", "issue", "intent"},
    "plan.md": {"status", "issue", "spec", "tiers", "reviewers"},
}
EXTENSIONS = (".md", ".nix", ".sh", ".py", ".yml", ".yaml", ".json", ".jsonc", ".conf", ".txt")
TITLED = re.compile(r"§(\d+) \(([^)]+)\)")
BARE = re.compile(r"§(\d+)(?! \()")
TICK = re.compile(r"`([^`\n]+)`")
LINKED = re.compile(r"\]\(([^)\s]+)\)")


def frontmatter(text):
    if not text.startswith("---\n"):
        return None
    end = text.find("\n---\n", 4)
    if end < 0:
        return None
    keys = {}
    for line in text[4:end].splitlines():
        m = re.match(r"^([a-z]+):\s*(.*)$", line)
        if m:
            keys[m[1]] = m[2].strip().strip("'\"").strip()
    return keys


def path_like(token, root, here):
    """A backticked token is checked when it names a file or directory of this repo."""
    if any(c in token for c in "<>*$ ~|{}") or token.startswith(("/", "..", "http", "-", ".#")):
        return False
    if "YYYY" in token:
        return False
    # A file extension or a trailing slash marks a path; `origin/main` and branch names have neither.
    return token.endswith("/") or token.rsplit("/", 1)[-1].endswith(EXTENSIONS)


def validate(root):
    errors = []
    skill = root / SKILL
    if not skill.is_dir():
        return [f"{SKILL} is missing"]

    sections = {}
    for line in (root / "AGENTS.md").read_text().splitlines():
        m = re.match(r"^## (\d+)\. (.+)$", line)
        if m:
            sections[m[1]] = m[2].strip()

    entry = skill / "SKILL.md"
    text = entry.read_text() if entry.is_file() else ""
    meta = frontmatter(text) or {}
    if meta.get("name") != "nixarchy-contribute":
        errors.append("SKILL.md: frontmatter name is not nixarchy-contribute")
    if not meta.get("description"):
        errors.append("SKILL.md: frontmatter description is empty")
    if len(text.splitlines()) > MAX_LINES:
        errors.append(f"SKILL.md: {len(text.splitlines())} lines, over the {MAX_LINES}-line budget")

    router = text.split("## What are you doing?", 1)[-1].split("\n## ", 1)[0]
    routed = set(TICK.findall(router))
    for rel in REQUIRED:
        if not (skill / rel).is_file():
            errors.append(f"{rel} is missing from the skill")
    for f in sorted(p for p in skill.rglob("*") if p.is_file() and p != entry):
        rel = f.relative_to(skill).as_posix()
        parent = rel.split("/", 1)[0] + "/" if "/" in rel else None
        if rel not in routed and parent not in routed:
            errors.append(f"SKILL.md: the router does not reach {rel}")

    for doc in sorted(skill.rglob("*.md")):
        name = doc.relative_to(root).as_posix()
        body = doc.read_text()
        for num, title in TITLED.findall(body):
            if sections.get(num) != title:
                errors.append(f"{name}: §{num} ({title}) does not match AGENTS.md "
                              f"({sections.get(num, 'no such section')})")
        for num in BARE.findall(body):
            if num not in sections:
                errors.append(f"{name}: §{num} is not a section of AGENTS.md")
        for token in TICK.findall(body):
            token = token.split(":", 1)[0]
            if path_like(token, root, doc.parent):
                token = token.rstrip("/")
                if not ((root / token).exists() or (doc.parent / token).exists()):
                    errors.append(f"{name}: `{token}` does not exist")
        for target in LINKED.findall(body):
            if not target.startswith(("http", "#", "mailto:")):
                if not (doc.parent / target.split("#", 1)[0]).exists():
                    errors.append(f"{name}: link {target} does not resolve")

    for tpl, keys in TEMPLATE_KEYS.items():
        f = skill / "templates" / tpl
        have = set((frontmatter(f.read_text()) or {}) if f.is_file() else {})
        for key in sorted(keys - have):
            errors.append(f"templates/{tpl}: frontmatter lacks {key}")

    link = root / LINK
    if not link.is_symlink():
        errors.append(f"{LINK} is not a symlink")
    elif os.readlink(link) != LINK_TARGET:
        errors.append(f"{LINK} points at {os.readlink(link)}, not {LINK_TARGET}")
    return errors


def fixture(base):
    """A minimal valid tree: every rule above holds."""
    (base / "tests").mkdir()
    (base / "tests" / "real.nix").write_text("")
    (base / "AGENTS.md").write_text("## 1. Prove your check fails\n## 5. Git mechanics\n")
    s = base / SKILL
    (s / "templates").mkdir(parents=True)
    (s / "SKILL.md").write_text("---\nname: nixarchy-contribute\ndescription: d\n---\n"
                                "## What are you doing?\n"
                                + " ".join(f"`{f}`" for f in REQUIRED if "/" not in f)
                                + " `templates/`\n## Rules\n`workflow.md` again\n")
    for f in REQUIRED:
        if "/" not in f and f != "workflow.md":
            (s / f).write_text("x\n")
    (s / "workflow.md").write_text("§1 (Prove your check fails), §5, `tests/real.nix`, "
                                   "`AGENTS.md`, [t](templates/plan.md)\n")
    for tpl, keys in TEMPLATE_KEYS.items():
        (s / "templates" / tpl).write_text("---\n" + "".join(f"{k}: x\n" for k in sorted(keys))
                                           + "---\n")
    (base / LINK).parent.mkdir(parents=True)
    os.symlink(LINK_TARGET, base / LINK)


def edit(path, old, new):
    text = path.read_text()
    assert old in text, (path, old)
    path.write_text(text.replace(old, new))


def relink(base, target):
    (base / LINK).unlink()
    os.symlink(target, base / LINK)


CASES = [
    ("a missing repository path", "does not exist",
     lambda b: edit(b / SKILL / "workflow.md", "tests/real.nix", "tests/gone.nix")),
    ("a missing top-level file", "does not exist",
     lambda b: edit(b / SKILL / "workflow.md", "`AGENTS.md`", "`AGENTZ.md`")),
    ("a path under a directory that does not exist", "does not exist",
     lambda b: edit(b / SKILL / "workflow.md", "tests/real.nix", "testz/real.nix")),
    ("a guide named only outside the router", "does not reach workflow.md",
     lambda b: edit(b / SKILL / "SKILL.md", "`workflow.md` `testing.md`", "`testing.md`")),
    ("a quoted empty description", "description is empty",
     lambda b: edit(b / SKILL / "SKILL.md", "description: d", 'description: ""')),
    ("a link relative to a nested guide", "does not resolve",
     lambda b: edit(b / SKILL / "workflow.md", "(templates/plan.md)", "(plan.md)")),
    ("a renamed section", "does not match AGENTS.md",
     lambda b: edit(b / "AGENTS.md", "Prove your check fails", "Prove checks fail")),
    ("a section that does not exist", "is not a section",
     lambda b: edit(b / SKILL / "workflow.md", "§5,", "§9,")),
    ("a template without a key", "frontmatter lacks tiers",
     lambda b: edit(b / SKILL / "templates" / "plan.md", "tiers: x\n", "")),
    ("a missing name", "name is not",
     lambda b: edit(b / SKILL / "SKILL.md", "name: nixarchy-contribute", "name: other")),
    ("an empty description", "description is empty",
     lambda b: edit(b / SKILL / "SKILL.md", "description: d", "description:")),
    ("a guide the router does not reach", "does not reach extra.md",
     lambda b: (b / SKILL / "extra.md").write_text("x\n")),
    ("a guide deleted with its router link", "testing.md is missing",
     lambda b: ((b / SKILL / "testing.md").unlink(),
                edit(b / SKILL / "SKILL.md", "`testing.md` ", ""))),
    ("a router that names a file that is gone", "does not exist",
     lambda b: (b / SKILL / "lessons.md").rename(b / SKILL / "lessons.txt")),
    ("a missing skill folder", "is missing",
     lambda b: shutil.rmtree(b / SKILL)),
    ("a symlink to another existing folder", "points at",
     lambda b: ((b / ".agents/skills/other").mkdir(), relink(b, "../../.agents/skills/other"))),
    ("a plain directory instead of a symlink", "is not a symlink",
     lambda b: ((b / LINK).unlink(), (b / LINK).mkdir())),
    ("an oversized SKILL.md", "over the",
     lambda b: edit(b / SKILL / "SKILL.md", "d\n---\n", "d\n---\n" + "x\n" * MAX_LINES)),
]


def self_test():
    with tempfile.TemporaryDirectory() as tmp:
        good = Path(tmp) / "good"
        good.mkdir()
        fixture(good)
        errors = validate(good)
        assert not errors, f"the valid fixture was refused: {errors}"
        print("PASS contribute-skill: the valid fixture passes")
        for i, (label, expect, mutate) in enumerate(CASES):
            base = Path(tmp) / f"case{i}"
            base.mkdir()
            fixture(base)
            mutate(base)
            errors = validate(base)
            assert any(expect in e for e in errors), f"{label}: expected '{expect}', got {errors}"
            print(f"PASS contribute-skill: refuses {label}")


def main():
    self_test()
    root = Path(sys.argv[1])
    errors = validate(root)
    for e in errors:
        print(f"contribute-skill: {e}", file=sys.stderr)
    if errors:
        return 1
    n = sum(1 for _ in (root / SKILL).rglob("*.md"))
    print(f"contribute-skill: {n} files, every reference resolves")
    return 0


if __name__ == "__main__":
    sys.exit(main())
