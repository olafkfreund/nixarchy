#!/usr/bin/env python3
"""Every `Why: <path>.md#<fragment>` opens the section it names (#2065).

Run from the repository root. Rules and their reasons: tests/AGENTS.md#why-pointers-2065
"""
import os
import re
import sys

SKIP_DIRS = {".git", "intent", "spec", "plan", "result"}
WHY = re.compile(r"Why: ")
POINTER = re.compile(r"([\w./-]+\.md)#([\w-]+)")  # every target after the marker, which may list several
ANCHOR = re.compile(r'\s*<a id="([^"]+)"></a>\s*$')
HEADING = re.compile(r"#{1,6} (.*)")
FENCE = re.compile(r"\s*(```|~~~)")


def slug(text):
    """GitHub's heading fragment: lowercase, drop punctuation, spaces to '-'."""
    return re.sub(r"[^\w\- ]", "", text.strip().lower()).replace(" ", "-")


def parse(path):
    """Explicit anchors, heading fragments and headings (line, fragment) of a document."""
    lines = open(path, encoding="utf-8").read().split("\n")
    anchors, fragments, headings, seen = {}, set(), [], {}
    fenced = False
    for i, line in enumerate(lines):
        if FENCE.match(line):
            fenced = not fenced
            continue
        if fenced:
            continue
        m = ANCHOR.match(line)
        if m:
            anchors[m.group(1)] = i
            continue
        m = HEADING.match(line)
        if m:
            s = slug(m.group(1))
            n = seen.get(s, 0)
            seen[s] = n + 1
            frag = s if n == 0 else f"{s}-{n}"
            fragments.add(frag)
            headings.append((i, frag))
    return lines, anchors, fragments, headings


def anchor_problem(lines, headings, aid, at):
    """Rule 3 or 4 for the explicit anchor `aid` on line `at`, or None."""
    j = at + 1
    while j < len(lines) and (not lines[j].strip() or ANCHOR.match(lines[j])):
        j += 1
    own = next((h for h in headings if h[0] == j), None)
    if own is None:
        return f"anchor #{aid} (line {at + 1}) is not on a heading"
    words = set(aid.split("-"))
    if words <= set(own[1].split("-")):
        return None
    other = next((h for h in headings if h[0] != j and words <= set(h[1].split("-"))), None)
    if other:
        return (
            f"anchor #{aid} (line {at + 1}) labels line {j + 1}, "
            f"but the section it names is at line {other[0] + 1}"
        )
    return None


def main():
    docs, failures, pointers = {}, [], 0
    for root, dirs, files in os.walk("."):
        dirs[:] = sorted(d for d in dirs if d not in SKIP_DIRS)
        for name in sorted(files):
            path = os.path.join(root, name)[2:]
            if os.path.islink(path):
                continue  # CLAUDE.md copies of an AGENTS.md: scanned once, as the target
            try:
                text = open(path, encoding="utf-8").read()
            except (UnicodeDecodeError, OSError):
                continue
            for n, line in enumerate(text.split("\n"), 1):
                why = WHY.search(line)
                if not why:
                    continue
                for m in POINTER.finditer(line, why.end()):
                    if line[: why.start()].count("`") % 2:
                        continue  # quoted in a code span: an example, not a link
                    pointers += 1
                    target, frag = m.groups()
                    where = f"{path}:{n}: Why: {target}#{frag}"
                    if not os.path.isfile(target):
                        failures.append(f"{where}: no such file")
                        continue
                    if target not in docs:
                        docs[target] = parse(target)
                    lines, anchors, fragments, headings = docs[target]
                    if frag in anchors:
                        problem = anchor_problem(lines, headings, frag, anchors[frag])
                        if problem:
                            failures.append(f"{where}: {problem}")
                    elif frag not in fragments:
                        failures.append(f"{where}: no heading or anchor has that fragment")
    # Rules 3 and 4 also cover anchors no pointer names yet, in every file a pointer targets.
    for target, (lines, anchors, _, headings) in sorted(docs.items()):
        for aid, at in anchors.items():
            problem = anchor_problem(lines, headings, aid, at)
            if problem and f"#{aid} " not in "\n".join(failures):
                failures.append(f"{target}: {problem}")
    if pointers == 0:
        print("FAILED: no pointers found, so nothing was checked")
        return 1
    for f in failures:
        print(f"FAILED: {f}")
    print(f"{pointers} pointers into {len(docs)} documents, {len(failures)} failures")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
