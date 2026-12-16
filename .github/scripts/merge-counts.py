#!/usr/bin/env python3
"""Resolve merge conflicts that differ only in derived counts (#2299).

Usage, inside a merge that stopped with conflicts:

    merge-counts.py <file>...

Every file must be one `readme-counts.sh` writes (its `readme="$root/..."`
lines, read at run time, never a second list). Per file it runs
`git merge-file -p <stage 2> <stage 1> <stage 3>` -- git's operand order,
file1 orig file2 -- so non-conflicting edits from both sides stay as git merged
them, and decides only the conflict blocks: when both sides are equal after
replacing plain counts and the number words `readme-counts.sh` spells, it takes
edge's side (stage 2), and `readme-counts.sh --fix` rewrites the counts later.
Any other difference -- prose, a version such as nixos-26.05, a date -- is
refused, so a change from main is never dropped.

Exit status: 0 every file resolved, written and staged; 1 a block was refused
(nothing written); 2 a file outside the set; 3 an error.
"""

import os
import re
import subprocess
import sys
import tempfile

# A digit run touching no `.`, `-`, `:`, `/`, `_` or letter: not part of a
# version, date or identifier.
COUNT = re.compile(r"(?<![\w.\-:/])\d+(?![\w.\-:/])")


def die(code, message):
    print(f"merge-counts: {message}", file=sys.stderr)
    sys.exit(code)


def git(*args, check=True):
    result = subprocess.run(["git", *args], capture_output=True)
    if check and result.returncode != 0:
        die(3, f"git {' '.join(args)} failed: {result.stderr.decode(errors='replace').strip()}")
    return result


def counted(script):
    """The files readme-counts.sh writes, and the number words it spells."""
    text = open(script, encoding="utf-8").read()
    files = set(re.findall(r'^\s*readme="\$root/([^"]+)"', text, re.M))
    body = re.search(r"^word_for\(\) \{(.*?)^\}", text, re.M | re.S)
    words = re.findall(r"\becho ([A-Z][a-z]+(?:-[a-z]+)?)", body.group(1)) if body else []
    if not files or not words:
        die(3, f"could not read the file set or the number words from {script}")
    return files, words


def normaliser(words):
    alternation = "|".join(re.escape(w) for w in sorted(words, key=len, reverse=True))
    count = re.compile(rf"{COUNT.pattern}|(?<![\w-])(?i:{alternation})(?![\w-])")
    # The literal text between counts, so no literal (say `N`) can pass for one.
    return lambda line: count.split(line)


def resolve(path, norm):
    """The merged text, or (None, the first differing line)."""
    stages = {}
    with tempfile.TemporaryDirectory() as tmp:
        for stage in ("2", "1", "3"):
            shown = git("show", f":{stage}:{path}", check=False)
            if shown.returncode != 0:
                if stage != "1":
                    return None, f"{path}: no stage {stage} (deleted on one side)"
                shown.stdout = b""
            stages[stage] = os.path.join(tmp, stage)
            with open(stages[stage], "wb") as handle:
                handle.write(shown.stdout)
        merged = git(
            "merge-file", "-p", "-L", "edge", "-L", "base", "-L", "main",
            stages["2"], stages["1"], stages["3"], check=False,
        )
    # Positive is the number of conflicts; above 127 is git's negative error, and
    # below 0 a signal, whose output is partial or empty.
    if merged.returncode < 0 or merged.returncode > 127:
        die(3, f"git merge-file failed on {path}: {merged.stderr.decode(errors='replace').strip()}")
    out, ours, theirs, state = [], [], [], None
    for line in merged.stdout.decode("utf-8").splitlines(keepends=True):
        if state is None and line.startswith("<<<<<<< "):
            state, ours, theirs = "ours", [], []
        elif state == "ours" and line.startswith("||||||| "):
            state = "base"
        elif state in ("ours", "base") and line.rstrip("\n") == "=======":
            state = "theirs"
        elif state == "theirs" and line.startswith(">>>>>>> "):
            if [norm(x) for x in ours] != [norm(x) for x in theirs]:
                for a, b in zip(ours + [""] * len(theirs), theirs + [""] * len(ours)):
                    if norm(a) != norm(b):
                        return None, f"{path}: not only a count: {(a or b).strip()}"
            out.extend(ours)
            state = None
        elif state == "ours":
            ours.append(line)
        elif state == "theirs":
            theirs.append(line)
        elif state is None:
            out.append(line)
    if state is not None:
        die(3, f"{path}: unterminated conflict block in git merge-file output")
    return "".join(out), None


def main(paths):
    if not paths:
        die(3, "no files given")
    top = git("rev-parse", "--show-toplevel").stdout.decode().strip()
    files, words = counted(os.path.join(top, ".github/scripts/readme-counts.sh"))
    outside = [p for p in paths if p not in files]
    if outside:
        die(2, "not a file readme-counts.sh writes: " + " ".join(outside))
    norm = normaliser(words)
    resolved = {}
    for path in paths:
        text, refusal = resolve(path, norm)
        if refusal:
            die(1, refusal)
        resolved[path] = text
    for path, text in resolved.items():
        with open(os.path.join(top, path), "w", encoding="utf-8") as handle:
            handle.write(text)
        git("add", "--", path)
    print("merge-counts: resolved count-only conflicts in " + " ".join(paths))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
