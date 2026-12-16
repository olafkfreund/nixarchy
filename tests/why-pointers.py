#!/usr/bin/env python3
"""Every `Why: <path>.md#<fragment>` opens the section it names (#2065).

Run from the repository root. Rules and their reasons: docs/internals/tests/evaluation.md#why-pointers-2065
"""
import os
import re
import sys

SKIP_DIRS = {".git", "intent", "spec", "plan", "result"}
SELF = "tests/why-pointers.py"  # its self-test fixtures are pointers into temporary files
WHY = re.compile(r"Why: ")
# Every target after the marker, which may list several. The fragment runs to
# whitespace or a list/prose delimiter, so a typo after a dot is not dropped.
POINTER = re.compile(r"([\w./-]+\.md)#([^\s,;()\[\]`'\"<>]+)")
ANCHOR = re.compile(r'\s*<a id="([^"]+)"></a>\s*$')
HEADING = re.compile(r" {0,3}#{1,6} (.*?)(?: +#+)? *$")
FENCE = re.compile(r" {0,3}(`{3,}|~{3,})(.*)$")


def code_spans(line):
    """(start, end) of each inline code span: a backtick run closed by one of the same length."""
    spans, runs = [], [m for m in re.finditer(r"(?<!\\)`+", line)]
    i = 0
    while i < len(runs):
        close = next((k for k in range(i + 1, len(runs)) if len(runs[k].group()) == len(runs[i].group())), None)
        if close is None:
            i += 1  # an unmatched run is literal text
            continue
        spans.append((runs[i].start(), runs[close].end()))
        i = close + 1
    return spans


def visible(text):
    """The heading text GitHub renders: link and image text kept, destinations and tags dropped."""
    text = re.sub(r"!?\[([^\]]*)\]\([^)]*\)", r"\1", text)
    return re.sub(r"<[^>]+>", "", text)


def slug(text):
    """GitHub's heading fragment: lowercase, drop punctuation, spaces to '-'."""
    return re.sub(r"[^\w\- ]", "", visible(text).strip().lower()).replace(" ", "-")


def parse(path):
    """Lines, explicit anchors (first occurrence), duplicate anchors, fragments and headings."""
    lines = open(path, encoding="utf-8").read().split("\n")
    anchors, duplicates, used, headings = {}, [], set(), []
    fence = None  # (character, length) of the open fence
    for i, line in enumerate(lines):
        m = FENCE.match(line)
        if m:
            run, rest = m.groups()
            if fence is None:
                fence = (run[0], len(run))
                continue
            if run[0] == fence[0] and len(run) >= fence[1] and not rest.strip():
                fence = None
                continue
        if fence:
            continue
        m = ANCHOR.match(line)
        if m:
            if m.group(1) in anchors:
                duplicates.append((m.group(1), i))
            else:
                anchors[m.group(1)] = i
            continue
        m = HEADING.match(line)
        if m:
            base = slug(m.group(1))
            frag, n = base, 0
            while frag in used:  # github-slugger: the next unused -N
                n += 1
                frag = f"{base}-{n}"
            used.add(frag)
            headings.append((i, frag))
    return lines, anchors, duplicates, used, headings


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


def sources():
    """Files to scan for pointers, each real file once: a link is read once, as itself or its target."""
    plain, links = [], []
    for root, dirs, files in os.walk("."):
        dirs[:] = sorted(d for d in dirs if d not in SKIP_DIRS)
        for name in sorted(files):
            path = os.path.join(root, name)[2:]
            if path != SELF:
                (links if os.path.islink(path) else plain).append(path)
    seen = set()
    for path in plain + links:
        real = os.path.realpath(path)
        if real not in seen:
            seen.add(real)
            yield path


def main():
    docs, failures, reported, pointers = {}, [], set(), 0
    for path in sources():
        try:
            text = open(path, encoding="utf-8").read()
        except (UnicodeDecodeError, OSError):
            continue
        for n, line in enumerate(text.split("\n"), 1):
            spans = None
            for why in WHY.finditer(line):
                spans = code_spans(line) if spans is None else spans
                if any(a <= why.start() < b for a, b in spans):
                    continue  # quoted in a code span: an example, not a link
                nxt = WHY.search(line, why.end())
                for m in POINTER.finditer(line, why.end(), nxt.start() if nxt else len(line)):
                    pointers += 1
                    target, frag = m.group(1), m.group(2).rstrip(".:")
                    where = f"{path}:{n}: Why: {target}#{frag}"
                    if not os.path.isfile(target):
                        failures.append(f"{where}: no such file")
                        continue
                    if target not in docs:
                        docs[target] = parse(target)
                    lines, anchors, _, fragments, headings = docs[target]
                    if frag in anchors:
                        problem = anchor_problem(lines, headings, frag, anchors[frag])
                        if problem:
                            failures.append(f"{where}: {problem}")
                            reported.add((target, anchors[frag]))
                    elif frag not in fragments:
                        failures.append(f"{where}: no heading or anchor has that fragment")
    # Rules 3 and 4 also cover anchors no pointer names yet, in every file a pointer targets.
    for target, (lines, anchors, duplicates, _, headings) in sorted(docs.items()):
        for aid, at in duplicates:
            failures.append(f"{target}: anchor #{aid} (line {at + 1}) repeats line {anchors[aid] + 1}")
        for aid, at in anchors.items():
            problem = anchor_problem(lines, headings, aid, at)
            if problem and (target, at) not in reported:
                failures.append(f"{target}: {problem}")
    if pointers == 0:
        print("FAILED: no pointers found, so nothing was checked")
        return 1
    for f in failures:
        print(f"FAILED: {f}")
    print(f"{pointers} pointers into {len(docs)} documents, {len(failures)} failures")
    return 1 if failures else 0


# (files, expected exit) for each case the review of #2065 found; run with --self-test.
# A case that expects a failure also holds a valid pointer, so "no pointers found"
# cannot satisfy it.
CASES = {
    "escaped backtick does not hide a pointer": ({"a.txt": "\\` Why: t.md#bad\nWhy: t.md#ok", "t.md": "# OK"}, 1),
    "an example in a code span is skipped": ({"a.txt": "`Why: t.md#bad` Why: t.md#ok", "t.md": "# OK"}, 0),
    "a real pointer after a quoted example": ({"a.txt": "`Why: t.md#x` Why: t.md#bad\nWhy: t.md#ok", "t.md": "# OK"}, 1),
    "a backtick run inside a tilde fence": ({"a.txt": "Why: t.md#ghost", "t.md": "~~~\n```\n# Ghost\n~~~\n# OK"}, 1),
    "duplicate suffixes skip a literal one": ({"a.txt": "Why: t.md#x-2", "t.md": "# X\n# X-1\n# X"}, 0),
    "the whole fragment is checked": ({"a.txt": "Why: t.md#ok.extra", "t.md": "# OK"}, 1),
    "a repeated anchor is reported": ({"a.txt": "Why: t.md#right", "t.md": '<a id="right"></a>\n# Right\n<a id="right"></a>\n# Right'}, 1),
    "a link heading slugs its text": ({"a.txt": "Why: t.md#manual", "t.md": "# [Manual](doc.md)"}, 0),
    "an anchor on the wrong section": ({"a.txt": "Why: t.md#the-b-part", "t.md": '<a id="the-b-part"></a>\n# A part\n# The B part'}, 1),
    "a listed second target": ({"a.txt": "Why: s.md, t.md#bad", "s.md": "# S", "t.md": "# OK"}, 1),
}


def self_test():
    import contextlib
    import io
    import tempfile

    bad = 0
    for name, (files, want) in CASES.items():
        with tempfile.TemporaryDirectory() as d:
            for f, body in files.items():
                with open(os.path.join(d, f), "w", encoding="utf-8") as h:
                    h.write(body + "\n")
            here = os.getcwd()
            os.chdir(d)
            try:
                with contextlib.redirect_stdout(io.StringIO()):
                    got = main()
            finally:
                os.chdir(here)
        if got != want:
            print(f"FAILED self-test: {name}: exit {got}, want {want}")
            bad = 1
    return bad


if __name__ == "__main__":
    sys.exit(self_test() if sys.argv[1:] == ["--self-test"] else main())
