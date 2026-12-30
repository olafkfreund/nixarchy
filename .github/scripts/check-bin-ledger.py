#!/usr/bin/env python3
"""Every shipped command is either upstream's, or a row saying why it is not.

nixarchy vendors Omarchy's whole `bin/` tree -- 431 commands at v4.0.2 -- and
ships 440. Nothing said which of them this port has its hands on, so an Omarchy
release could add, rename or absorb a command and the only thing that noticed
was a human reading a diff.

The idea is Omahedron's (schema/scripts.lock.json, checks/ledgers.py), and it is
a good one. The shape here is deliberately not theirs, for a measured reason:
384 of the 431 shipped commands are byte-identical to upstream below the shebang
-- `patchShebangs` rewrites line 1 of every script, and nothing else differs.
Omahedron hand-maintains a row for all 432. Writing 384 rows that restate what
`cmp` already proves is the failure mode omarchy-patched-files.sh names out
loud: a hand list that agrees with itself proves nothing.

So the class is DERIVED here, and data/bin-ledger.nix carries only the rows
where the port diverges -- the reason, which no comparison can derive. The check
then asserts derived == declared, both directions.

The class answers "did this file change" and cannot answer "what does this file
do". So beside it there is a behaviour scan (PATTERNS below) that reads what a
shipped script actually calls -- ufw, an enable, a usermod, a write under /etc --
and holds each match against an `allow` field, on the same biconditional. That is
the half that survives an Omarchy bump: a vendored script that GAINS one of those
calls stays byte-identical to the new upstream, and the class alone would pass it.

Modes:

  (default)  check.  Exits non-zero with every problem named.
  --report   one line per finding, for the bump PR body.
  --seed     print skeleton rows for everything unclassified, with the derived
             class filled in and reason = "FIXME". The check REJECTS "FIXME",
             so a seeded ledger cannot pass CI until a person writes the reasons.

Stdlib only, and it refuses to run on an empty tree rather than reporting
nothing -- same discipline as check-menu-mapping.py's "no install rows found".
"""

import argparse
import os
import re
import sys

# Floors. Every enumerating check in this repo has one, because the dangerous
# failure is not a wrong answer, it is a check that stopped seeing its subject
# and reported nothing. `scanned >= 300` in build.yml's pacman step, and
# `derived_or_die` in omarchy-patched-files.sh, are the same idea.
MIN_UPSTREAM = 400
MIN_SHIPPED = 400
MIN_VENDOR = 300
MIN_ROWS = 20
MIN_MATCHES = 40

# A class the ledger may declare. `vendor` is derived and normally unwritable --
# a row for a file identical to upstream is a rubber stamp -- with one exception
# carved out below for the pacman allowlist this check subsumes.
CLASSES = ("patch", "replace", "new", "vendor", "built")
# Compiled from upstream's source by a package of ours, so in no bin/ to compare with (#2432).
BUILT = {"omarchy-agents-core", "omarchy-computer-core", "omarchy-theme-core"}

# Upstream's package manager, and the AUR helper it reaches for. Word-boundary
# matched after comments are stripped, so prose about pacman does not count.
PACMAN = re.compile(r"\b(pacman|yay)\b")

# What a script DOES, as opposed to whether it changed.
#
# The derived class answers "does this file differ from upstream" very well and
# says nothing about what the file is for. A vendored command that gains
# `systemctl enable`, `usermod` or a write under /etc at the next Omarchy bump
# is byte-identical to the new upstream, derives as `vendor`, and passes -- so
# the classification cannot see the one change that matters most on NixOS,
# where those paths are declarative and an imperative one does not survive a
# rebuild.
#
# So: a script matching a group needs a row naming that group in `allow`, and a
# row naming a group the script no longer matches is stale. Both directions,
# same as everything else here.
#
# The fail-closed pattern-group scheme is zicochaos/omarchy-nix's idea (MIT);
# the patterns, the groups and the code below are ours.
#
# These over-match on purpose. `cp /etc/skel/. ~/` reads /etc and counts as an
# etc-write; heredoc prose naming usermod counts as account-tools, because
# comment-stripping cannot see inside a heredoc. A false positive costs one row
# saying so, which is an audit; a false negative costs the whole point.
PATTERNS = {
    "ufw": r"\bufw\b",
    "systemctl-system": (
        r"\bsystemctl\b(?![^\n]*--user)[^\n]*\b(?:enable|disable|mask|unmask)\b"
    ),
    "systemctl-user": r"\bsystemctl\s+--user\b",
    "etc-write": (
        r">>?\s*/etc/"
        r"|\b(?:tee|cp|mv|ln|install|mkdir|rm|chmod|chown|touch)\b[^\n]*\s/etc/"
        r"|\bsed\b[^\n]*\s-i\b[^\n]*\s/etc/"
    ),
    "boot-write": (
        r"\b(?:bootctl|grub-install|grub-mkconfig"
        r"|limine-update|limine-install|limine-deploy|limine-snapper-sync)\b"
        r"|>>?\s*/boot/"
        r"|\b(?:tee|cp|mv|ln|install|mkdir|rm|chmod|chown|touch)\b[^\n]*\s/boot/"
    ),
    "modprobe": r"\b(?:modprobe|rmmod|insmod)\b",
    "account-tools": r"\b(?:usermod|useradd|userdel|groupadd|gpasswd|chsh|visudo)\b",
    "kernel-ctl": r"\bsysctl\s+-w\b|>\s*/proc/sys/|>\s*/sys/",
    "initrd-boot": r"\b(?:mkinitcpio|dracut|update-initramfs)\b",
    "rfkill": r"\brfkill\b",
    "nmcli-radio": r"\bnmcli\s+radio\b",
    "ctl-set": r"\b(?:timedatectl|hostnamectl|localectl|loginctl)\s+set-",
    # Runs on a machine other than the one that built it, so nothing here can
    # say what resolves at the far end. Not watertight: a bare `ssh laptop`, or
    # an ssh built up in a variable, escapes it. The lookbehind skips
    # GIT_SSH_COMMAND's `:-ssh -oBatchMode` and gh's `-p ssh`, a protocol name.
    "remote-exec": r"""(?<![-\w])(?<!-p )ssh\s+[-"'$]|["']ssh["']\s*,""",
}
PATTERNS = {group: re.compile(rx) for group, rx in PATTERNS.items()}


def die(message):
    print(f"bin-ledger: {message}", file=sys.stderr)
    sys.exit(1)


def body(path):
    """A script's text below its shebang.

    patchShebangs rewrites line 1 of all 431 scripts, so comparing whole files
    reports every one of them as modified -- measured: 2 identical whole, 384
    identical below the shebang. The shebang is the build's business, not the
    ledger's.
    """
    try:
        with open(path, "rb") as handle:
            data = handle.read()
    except OSError:
        return None
    newline = data.find(b"\n")
    return data if newline < 0 else data[newline + 1 :]


def strip_comments(text):
    """Comment-stripped source, for the pacman scan.

    A bin that only MENTIONS pacman in a comment is not calling it. The
    allowlist step this replaces stripped comments the same way; keeping the
    behaviour keeps the migration honest.
    """
    return "\n".join(re.sub(r"#.*", "", line) for line in text.splitlines())


def strip_ledger_comments(text):
    """Remove Nix comments without cutting a # inside a quoted reason."""
    return re.sub(
        r'("(?:\\.|[^"\\])*")|#[^\n]*',
        lambda match: match.group(1) or "",
        text,
    )


def scan(shipped_bin, shipped):
    """{name: {group, ...}} for every shipped command that mutates the system.

    Comment-stripped, like the pacman scan, and for the same reason: a bin that
    only MENTIONS systemctl is not calling it.
    """
    matched = {}
    for name in sorted(shipped):
        try:
            with open(
                os.path.join(shipped_bin, name), encoding="utf-8", errors="replace"
            ) as handle:
                text = strip_comments(handle.read())
        except OSError:
            continue
        groups = {g for g, rx in PATTERNS.items() if rx.search(text)}
        if groups:
            matched[name] = groups

    total = sum(len(groups) for groups in matched.values())
    if total < MIN_MATCHES:
        die(
            f"the behaviour scan matched {total} time(s) across "
            f"{len(matched)} command(s), expected at least {MIN_MATCHES}.\n"
            "  A scan that sees nothing reports that nothing needs a row, "
            "which is the one failure this file exists to refuse. Either the "
            "patterns stopped compiling against real scripts, or the tree "
            "moved."
        )
    return matched


def derive(upstream_bin, shipped_bin, nix_bin):
    """Classify every shipped command by comparing the two trees.

    Returns {name: class} plus the two name sets, so the caller can assert about
    what is missing as well as what is present.
    """
    upstream = {
        entry
        for entry in os.listdir(upstream_bin)
        if os.path.isfile(os.path.join(upstream_bin, entry))
    }
    shipped = {
        entry
        for entry in os.listdir(shipped_bin)
        if os.path.isfile(os.path.join(shipped_bin, entry))
        and not entry.startswith(".")
    }

    if len(upstream) < MIN_UPSTREAM:
        die(
            f"upstream bin/ has {len(upstream)} commands, expected at least "
            f"{MIN_UPSTREAM}.\n"
            "  Either the tree moved or this check is looking in the wrong "
            "place. It refuses rather than reporting that nothing needs a row."
        )
    if len(shipped) < MIN_SHIPPED:
        die(
            f"the built package ships {len(shipped)} commands, expected at "
            f"least {MIN_SHIPPED}. Same reasoning as above."
        )

    # nix-bin's own convention, already enforced at build time in
    # pkgs/omarchy/default.nix: a file with no upstream counterpart must say so.
    replaced, brand_new = set(), set()
    for entry in sorted(os.listdir(nix_bin)):
        path = os.path.join(nix_bin, entry)
        if not os.path.isfile(path):
            continue
        with open(path, encoding="utf-8", errors="replace") as handle:
            marked = any(line.startswith("# nixarchy:new") for line in handle)
        (brand_new if marked else replaced).add(entry)

    derived = {}
    for name in sorted(shipped):
        if name in brand_new:
            derived[name] = "new"
        elif name in replaced:
            derived[name] = "replace"
        elif name not in upstream and name in BUILT:
            derived[name] = "built"
        elif name not in upstream:
            # Shipped, not upstream's, and not from nix-bin. Nothing produces
            # this today -- the pacman shim people reach for as the example is
            # its own derivation (pkgs/omarchy/default.nix:267), in a different
            # store path -- so treat it as unclassifiable rather than inventing
            # a class no mechanism creates.
            derived[name] = "unknown"
        elif body(os.path.join(shipped_bin, name)) == body(
            os.path.join(upstream_bin, name)
        ):
            derived[name] = "vendor"
        else:
            derived[name] = "patch"

    vendored = sum(1 for cls in derived.values() if cls == "vendor")
    if vendored < MIN_VENDOR:
        die(
            f"only {vendored} of {len(shipped)} commands look vendored, "
            f"expected at least {MIN_VENDOR}.\n"
            "  That is not 431 commands needing rows -- it is the comparison "
            "breaking. Check whether patchShebangs still rewrites only line 1."
        )

    return derived, upstream, shipped


def allowance(row, edge):
    return (
        set((row.get("allow") or "").split())
        | set((row.get("edge_allow" if edge else "tag_allow") or "").split())
        | pending(row)
    )


def pending(row):
    # Allowed but not required: a call one supported pin makes and an older one does not yet (#2070).
    return set((row.get("pending_allow") or "").split())


def problems(ledger, derived, upstream, shipped, shipped_bin, matched, edge):
    """Every way the ledger and the trees can disagree."""
    found = []

    if len(ledger) < MIN_ROWS:
        found.append(
            f"the ledger has {len(ledger)} rows, expected at least {MIN_ROWS}. "
            "An empty ledger agrees with everything, so it is refused."
        )
        return found

    # 1. Nothing upstream is ever dropped. pkgs/omarchy/default.nix deletes no
    #    bin -- it prunes dev directories only -- and that is a promise worth
    #    checking rather than a fact worth assuming.
    for name in sorted(upstream - shipped):
        found.append(
            f"{name}: upstream ships it and this port does not.\n"
            "    nixarchy drops no upstream command. If that changed on "
            "purpose, this check needs a `drop` class and a row explaining it."
        )

    # 2 and 3. Both directions of the same disagreement.
    for name in sorted(set(derived) | set(ledger)):
        declared = ledger.get(name)
        actual = derived.get(name)

        if declared is None:
            if actual != "vendor":
                found.append(
                    f"{name}: shipped as `{actual}` and has no row.\n"
                    f"    Add one to data/bin-ledger.nix saying why this port "
                    f"diverges. `--seed` prints a skeleton."
                )
            continue

        if actual is None:
            found.append(
                f"{name}: has a row and is not shipped.\n"
                "    Upstream renamed or removed it, or nix-bin lost a file. "
                "Delete the row, or fix what stopped shipping it."
            )
            continue

        if declared.get("class") != actual:
            found.append(
                f"{name}: the row says `{declared.get('class')}` and the build "
                f"produces `{actual}`.\n"
                "    A patch row gone vendor usually means upstream adopted the "
                "change -- delete the row. The other direction means something "
                "started diverging without anyone saying why."
            )
            continue

        # 4. The rubber stamp. A row for a file identical to upstream restates
        #    `cmp`, unless it is carrying a pacman reason (see below).
        if (
            actual == "vendor"
            and not declared.get("pacman")
            and not allowance(declared, edge)
        ):
            found.append(
                f"{name}: a row for a file identical to upstream.\n"
                "    Vendored commands do not get rows -- the comparison "
                "already proves it. Delete this, unless it needs a `pacman` "
                "or an allowance field -- the two things a vendor row may carry, "
                "because neither restates the comparison."
            )

        reason = (declared.get("reason") or "").strip()
        if not reason or "FIXME" in reason:
            found.append(
                f"{name}: reason is empty or still FIXME.\n"
                "    `--seed` fills the class in; the reason is the part only a "
                "person can write, and it is the whole value of the row."
            )

    # 5. The stub biconditional, and only where it can be honest.
    #    nixarchy stubs three ways -- a nix-bin refusal, a --replace-fail branch,
    #    and a sed range-deletion -- and the last two are indistinguishable from
    #    an ordinary patch from the outside. So this is checked for nix-bin
    #    files, where one marker line makes it true, and left as annotation
    #    elsewhere rather than pretended.
    for name, row in sorted(ledger.items()):
        if derived.get(name) not in ("replace", "new"):
            continue
        text = body(os.path.join(shipped_bin, name)) or b""
        marked = b"# nixarchy:stub" in text
        if marked != bool(row.get("stub")):
            found.append(
                f"{name}: `stub = {bool(row.get('stub'))}` and the shipped file "
                f"{'has' if marked else 'has no'} a `# nixarchy:stub` marker.\n"
                "    The marker and the row have to agree, or neither means "
                "anything."
            )

    # 6. The pacman scan, which this check subsumes from build.yml. Same walk,
    #    same comment-stripping, and the same three directions: a bin that calls
    #    pacman without a row, a row whose bin went clean, and a row for a bin
    #    that no longer exists (covered by 3 above).
    for name in sorted(shipped):
        path = os.path.join(shipped_bin, name)
        try:
            with open(path, encoding="utf-8", errors="replace") as handle:
                text = handle.read()
        except OSError:
            continue
        calls = bool(PACMAN.search(strip_comments(text)))
        declared_pacman = bool(ledger.get(name, {}).get("pacman"))

        if calls and not declared_pacman:
            found.append(
                f"{name}: calls pacman or yay and has no `pacman` reason.\n"
                "    Either it needs one, saying why an Arch-only path is "
                "carried and unreachable here, or the call needs patching out."
            )
        elif declared_pacman and not calls:
            found.append(
                f"{name}: carries a `pacman` reason and no longer calls it.\n"
                "    Upstream cleaned it up. Prune the field, so the ledger "
                "keeps meaning what it says."
            )

    # 7. The behaviour scan, on the same biconditional as the pacman one. A
    #    command that mutates the system needs a row naming the groups it
    #    matches; a row naming a group the command no longer matches is stale,
    #    which is how an upstream cleanup gets noticed instead of assumed.
    for name in sorted(set(matched) | set(ledger)):
        actual = matched.get(name, set())
        declared = allowance(ledger.get(name, {}), edge)

        for group in sorted(actual - declared):
            found.append(
                f"{name}: matches `{group}` and its row does not allow it.\n"
                f"    Add `allow = \"{' '.join(sorted(actual))}\";` and say in "
                "the reason why that path is carried here, or patch it out. "
                "The class only says the file changed; this says what it does."
            )
        for group in sorted(declared - actual - pending(ledger.get(name, {}))):
            found.append(
                f"{name}: allows `{group}` and no longer matches it.\n"
                "    Upstream cleaned it up, or a patch of ours removed the "
                "call. Prune the group, so the allowance keeps meaning "
                "something."
            )

    return found


def seed(ledger, derived, matched, upstream_dir, names=None):
    """Skeleton rows for everything unclassified, class filled, reason not."""
    rows = []
    for name in sorted(derived):
        if name in ledger or (names is not None and name not in names):
            continue
        groups = sorted(matched.get(name, ()))
        if derived[name] == "vendor" and not groups:
            continue
        allow = f'    allow = "{" ".join(groups)}";\n' if groups else ""
        # The §8 gate: a row for an upstream command holds only where the source
        # has it, so the seed is right on main's tag and edge's pin alike (#2299).
        gate = (
            f'    upstreamFile = "bin/{name}";\n'
            if os.path.isfile(os.path.join(upstream_dir, "bin", name))
            else ""
        )
        rows.append(
            f'  "{name}" = {{\n'
            f'    class = "{derived[name]}";\n'
            f'    reason = "FIXME";\n'
            f"{allow}"
            f"{gate}"
            f"  }};"
        )
    return rows


SEED_HEADER = (
    "Proposed rows (every reason is FIXME: read the command, decide, then paste):"
)


def selftest():
    """A small fixture tree: a missing row is named and seeded with its gate."""
    import contextlib
    import io
    import tempfile

    global MIN_UPSTREAM, MIN_SHIPPED, MIN_VENDOR, MIN_MATCHES
    # The floors guard a scan of the real tree; this fixture is deliberately small.
    MIN_UPSTREAM = MIN_SHIPPED = MIN_VENDOR = 1
    MIN_MATCHES = 0
    with tempfile.TemporaryDirectory() as root:
        dirs = {d: os.path.join(root, d) for d in ("upstream/bin", "shipped/bin", "nixbin")}
        for d in dirs.values():
            os.makedirs(d)

        def write(d, name, text):
            with open(os.path.join(dirs[d], name), "w", encoding="utf-8") as handle:
                handle.write("#!/bin/sh\n" + text)

        write("upstream/bin", "omarchy-same", "echo same\n")
        write("shipped/bin", "omarchy-same", "echo same\n")
        rows = []
        for i in range(MIN_ROWS):
            write("upstream/bin", f"omarchy-p{i}", "echo upstream\n")
            write("shipped/bin", f"omarchy-p{i}", "echo patched\n")
            rows.append(f'  "omarchy-p{i}" = {{ class = "patch"; reason = "fixture"; }};')
        write("upstream/bin", "omarchy-missing", "echo upstream\n")
        write("shipped/bin", "omarchy-missing", "echo patched\n")
        write("nixbin", "omarchy-nixonly", "# nixarchy:new\necho new\n")
        write("shipped/bin", "omarchy-nixonly", "# nixarchy:new\necho new\n")
        ledger = os.path.join(root, "bin-ledger.nix")
        with open(ledger, "w", encoding="utf-8") as handle:
            handle.write("{\n" + "\n".join(rows) + "\n}\n")
        out, err = io.StringIO(), io.StringIO()
        argv = sys.argv
        sys.argv = [argv[0], "--upstream", os.path.join(root, "upstream"),
                    "--shipped", os.path.join(root, "shipped"),
                    "--nix-bin", dirs["nixbin"], "--ledger", ledger]
        try:
            with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
                status = main()
        finally:
            sys.argv = argv
    out, err = out.getvalue(), err.getvalue()
    checks = {
        "the check fails": status == 1,
        "the missing command's own finding": "omarchy-missing: shipped as `patch` and has no row." in err,
        "the seed header": SEED_HEADER in out,
        "a gated seed row for the upstream command":
            '"omarchy-missing" = {\n    class = "patch";\n    reason = "FIXME";\n    upstreamFile = "bin/omarchy-missing";\n  };' in out,
        "an ungated seed row for the nix-bin-only command":
            '"omarchy-nixonly" = {\n    class = "new";\n    reason = "FIXME";\n  };' in out,
        "no seed row for a command with a row": '"omarchy-p0"' not in out,
    }
    failed = [name for name, ok in checks.items() if not ok]
    if failed:
        print("bin-ledger selftest failed: " + "; ".join(failed), file=sys.stderr)
        print("--- stdout\n" + out + "--- stderr\n" + err, file=sys.stderr)
        return 1
    print(f"bin-ledger selftest: {len(checks)} assertions hold")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--upstream", required=True, help="omarchy source tree")
    parser.add_argument("--shipped", required=True, help="built share/omarchy")
    parser.add_argument("--nix-bin", required=True, help="pkgs/omarchy/nix-bin")
    parser.add_argument("--ledger", required=True, help="data/bin-ledger.nix")
    parser.add_argument("--report", action="store_true", help="one line each")
    parser.add_argument("--seed", action="store_true", help="skeleton rows")
    parser.add_argument("--edge", action="store_true", help="check the edge pin")
    args = parser.parse_args()

    # Nix, read by regex, and not JSON.
    #
    # The ledger belongs in data/ beside apps.nix, services.nix and
    # menu-exceptions.nix, because the load-bearing part of it is the prose --
    # a per-row reason and the header stating the rule that keeps the file
    # honest, neither of which survives JSON. This script stays stdlib-only for
    # the same reason check-menu-mapping.py does, and reads the file the same
    # way that one reads data/apps.nix: a regex over the text rather than an
    # evaluation of Nix.
    #
    # --seed is exempt. It exists to produce a ledger for a repository that has
    # none, and requiring the file it is about to write made it unusable for
    # its only purpose -- it died on the empty file with a JSONDecodeError.
    ledger = {}
    if os.path.exists(args.ledger):
        text = strip_ledger_comments(open(args.ledger, encoding="utf-8").read())
        for name, row_body in re.findall(
            r'"([^"]+)"\s*=\s*\{((?:[^"]|"(?:\\.|[^"\\])*")*?)\};', text
        ):
            if name in ledger:
                die(f"{name}: two rows in the ledger; the later one would silently replace the earlier")
            # Parsed apart from the known-field list below, which edge also edits, so the two merge cleanly.
            pending_field = re.compile(r'\s*pending_allow\s*=\s*"((?:\\.|[^"\\])*)"\s*;')
            pending_matches = pending_field.findall(row_body)
            if len(pending_matches) > 1:
                die(f"{name}: duplicate field 'pending_allow'")
            row = {"pending_allow": pending_matches[0]} if pending_matches else {}
            row_body = pending_field.sub("", row_body)
            field = re.compile(r'\s*(\w+)\s*=\s*"((?:\\.|[^"\\])*)"\s*;')
            position = 0
            while position < len(row_body):
                match = field.match(row_body, position)
                if not match:
                    if not row_body[position:].strip():
                        break
                    die(f"{name}: invalid field syntax near {row_body[position:].strip()[:60]!r}; fields must be quoted strings")
                key, value = match.groups()
                if key not in {"class", "reason", "allow", "pacman", "stub", "edge", "edge_allow", "tag_allow", "adopted", "upstreamFile", "upstreamContains", "pacmanFile"}:
                    die(f"{name}: unknown field {key!r}")
                if key in row:
                    die(f"{name}: duplicate field {key!r}")
                row[key] = value
                position = match.end()
            ledger[name] = row
    elif not args.seed:
        die(f"no ledger at {args.ledger}")

    for name, row in ledger.items():
        if row.get("class") not in CLASSES:
            die(f"{name}: class {row.get('class')!r} is not one of {CLASSES}")
        if "edge" in row and row["edge"] not in ("only", "absent"):
            die(f"{name}: edge must be 'only' or 'absent'")
        if "upstreamFile" in row and any(
            part in ("", ".", "..") for part in row["upstreamFile"].split("/")
        ):
            die(f"{name}: upstreamFile must be a relative source path")
        if "upstreamContains" in row and not row["upstreamContains"]:
            die(f"{name}: upstreamContains must be a nonempty source marker")
        groups = set()
        for key in ("allow", "edge_allow", "tag_allow", "pending_allow"):
            current = set((row.get(key) or "").split())
            for group in current:
                if group not in PATTERNS:
                    die(
                        f"{name}: {key} names {group!r}, which is not a pattern "
                        f"group. Known groups: {', '.join(sorted(PATTERNS))}"
                    )
                if group in groups:
                    die(f"{name}: {group!r} appears in more than one allowance")
            groups.update(current)

    ledger = {
        name: row for name, row in ledger.items()
        if row.get("edge") not in (("absent",) if args.edge else ("only",))
        and (
            "upstreamFile" not in row
            or os.path.isfile(os.path.join(args.upstream, row["upstreamFile"]))
        )
    }

    for row in ledger.values():
        if "pacmanFile" in row and not os.path.isfile(os.path.join(args.upstream, row["pacmanFile"])):
            row.pop("pacman", None)

    upstream_bin = os.path.join(args.upstream, "bin")
    shipped_bin = os.path.join(args.shipped, "bin")
    derived, upstream, shipped = derive(upstream_bin, shipped_bin, args.nix_bin)
    for name, row in list(ledger.items()):
        marker = row.get("upstreamContains")
        if marker and name in upstream:
            source = body(os.path.join(upstream_bin, name))
            if source is not None and marker.encode() not in source:
                del ledger[name]
    matched = scan(shipped_bin, shipped)

    # An edge-only row for a command an older quattro pin lacks is reported,
    # not failed, so edge's fallback build of that pin still passes (#1896).
    if args.edge:
        pending = sorted(n for n, r in ledger.items()
                         if r.get("edge") == "only" and n not in shipped)
        if pending:
            print("edge-only rows this pin does not have yet: " + " ".join(pending))
        for n in pending:
            del ledger[n]
        # A row whose change a newer quattro adopted holds for older pins only.
        adopted = sorted(n for n, r in ledger.items()
                         if r.get("adopted") and derived.get(n) == "vendor")
        if adopted:
            print("rows this pin vendors unchanged (adopted upstream): " + " ".join(adopted))
        for n in adopted:
            del ledger[n]

    if args.seed:
        rows = seed(ledger, derived, matched, args.upstream)
        print(f"# {len(rows)} rows need writing. reason = FIXME will not pass.")
        print("\n".join(rows))
        return 0

    found = problems(ledger, derived, upstream, shipped, shipped_bin, matched, args.edge)

    if args.report:
        if not found:
            print(
                f"Every one of the {len(shipped)} shipped commands is upstream's "
                f"or has a row: {len(ledger)} rows, "
                f"{sum(1 for c in derived.values() if c == 'vendor')} vendored "
                f"untouched, "
                f"{sum(len(g) for g in matched.values())} behaviour match(es) "
                "allowed."
            )
        for problem in found:
            print("- " + problem.splitlines()[0])
        return 0

    if found:
        print(
            f"data/bin-ledger.nix and the built package disagree, "
            f"{len(found)} time(s):\n",
            file=sys.stderr,
        )
        for problem in found:
            print("  " + problem, file=sys.stderr)
        print(
            "\n  The ledger records what this port does to upstream's commands "
            "and why.\n"
            "  Vendored commands are not listed -- a row is a claim that the "
            "shipped\n  file differs, and the build is what decides whether it "
            "does.",
            file=sys.stderr,
        )
        # The same condition problems() names as "has no row".
        missing = {n for n, c in derived.items() if n not in ledger and c != "vendor"}
        rows = seed(ledger, derived, matched, args.upstream, missing) if missing else []
        if rows:
            print(SEED_HEADER)
            print("\n".join(rows))
        return 1

    counts = {}
    for cls in derived.values():
        counts[cls] = counts.get(cls, 0) + 1
    summary = ", ".join(f"{n} {cls}" for cls, n in sorted(counts.items()))
    scanned = sum(len(groups) for groups in matched.values())
    print(
        f"{len(shipped)} commands: {summary}. {len(ledger)} rows, all true. "
        f"{scanned} behaviour match(es) across {len(matched)} command(s), "
        "all allowed."
    )
    return 0


if __name__ == "__main__":
    sys.exit(selftest() if sys.argv[1:] == ["selftest"] else main())
