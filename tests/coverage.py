"""Every Install row upstream offers, against what the selection covers.

Run from tests/options.nix. A row added by an Omarchy bump cannot then go
unmapped without someone deciding it should -- and a row upstream *removes*
shows up too, so the exception list cannot rot into a list of things that no
longer exist.

The exceptions are named rather than counted. "How many are unmapped" is a
number that drifts quietly; "which ones, and why" is a decision.
"""

import json
import os
import re
import sys

raw = open(os.environ["menuFile"]).read()
# The two transformations MenuModel.js applies.
raw = re.sub(r"^\s*//[^\n]*(\n|$)", "", raw, flags=re.M)
raw = re.sub(r",(\s*[}\]])", r"\1", raw)

upstream_ids = set(json.loads(raw))
rows = {
    k
    for k, v in json.loads(raw).items()
    if k.startswith("install.") and "action" in v
}
known = set(os.environ["mapped"].split()) | set(os.environ["notApps"].split())
if "install.ai.desktop.amp" in rows:
    renamed = {
        "install.ai.amp": "install.ai.desktop.amp",
        "install.ai.chatgpt": "install.ai.desktop.chatgpt",
        "install.ai.claude": "install.ai.desktop.claude",
        "install.ai.grok-bot": "install.ai.desktop.grok-bot",
        "install.ai.hermes": "install.ai.desktop.hermes",
        "install.ai.lm-studio": "install.ai.desktop.lm-studio",
        "install.ai.ollama": "install.ai.cli.ollama",
        "install.ai.openclaw": "install.ai.desktop.openclaw",
        "install.ai.perplexity": "install.ai.desktop.perplexity",
        "install.ai.t3-code": "install.ai.desktop.t3-code",
    }
    known = {renamed.get(k, k) for k in known}

unmapped = sorted(rows - known)
# Only Install rows can go stale here: an app may map a row elsewhere in the
# menu (quattro moved dictation to setup.default.dictation, #1278).
stale = sorted(k for k in known - rows if k.startswith("install."))
# An edge-only app row an older edge pin lacks (a refused candidate's fallback)
# is dropped from the menu there, so it is reported, not fatal (#1896).
# shortcut: on the newest pin too, a row upstream later drops is only reported;
# it fails once main adopts the pin and the row loses its edge marker.
pending = sorted(set(stale) & set(os.environ.get("edgeOnly", "").split()))
stale = [k for k in stale if k not in pending]
if pending:
    print("edge-only rows this pin's menu does not have yet: " + " ".join(pending))

if unmapped:
    sys.exit(
        "these Install rows are neither in data/apps.nix nor listed as "
        "actions:\n  " + " ".join(unmapped)
        + "\nMap them, or say in tests/options.nix why they are not apps."
    )
if stale:
    sys.exit(
        "these are mapped or excused but no longer exist upstream:\n  "
        + " ".join(stale)
        + "\nAn Omarchy bump removed them; drop them here too."
    )
print(f"all {len(rows)} Install rows are mapped or accounted for")

# ---- every command a menu row names must exist ---------------------------
# A row whose command is gone renders normally and does nothing when chosen,
# which is the quietest way for an Omarchy bump to break the desktop.
#
# Both prefixes, and the merged menu rather than the package's own, because
# together those two narrownesses left every row nixarchy writes unchecked.
#
# The pattern was `\bomarchy-`, so `nixarchy-apply`, `nixarchy-search`,
# `nixarchy-app-enable`, `nixarchy-app-disable`, `nixarchy-app-remove` and
# `nixarchy-service-enable` were invisible to it -- our commands, the ones
# with no upstream keeping their names still, the ones a refactor here renames
# in a single commit. And the file it read was the package's menu, which is
# upstream's plus the Ask rows; the rows those commands appear in are written
# by modules/apps.nix into the merged defaults ($treeMenu) that OMARCHY_PATH
# points at, so even a widened pattern aimed at the old file would have found
# nothing to check. Between them: 75 rows -- every Install and Remove row for
# an app, every service row, Apply changes, Search -- named a command no check
# had ever confirmed exists. Renaming one of those writeShellApplications and
# missing its menu row cost nothing at build time and produced a row that
# still drew, still highlighted, and did nothing when chosen.
#
# `have` is two places for the same reason the names are two families:
# Omarchy's scripts are files in the tree's bin/, ours are packages on the
# reference machine's system PATH.
#
# Two shapes are excluded because they are not invocations. `when:` guards can
# name an *Arch package* -- install.editor.emacs tests
# `omarchy-pkg-present omarchy-emacs`, which is a package, not a command. And
# remove.webapp greps Exec= lines for `omarchy-webapp-handler`, which is a
# pattern. Both were flagged the first time this ran, and both are fine.
# A third (#913): the Plugin Browser's id, io.github.olafkfreund.nixarchy-plugin-browser,
# is the ARGUMENT to `nixarchy-plugin` in setup.plugin.add, and `\b` matches
# after its last dot. The command in that row is `nixarchy-plugin`, checked.
tree_raw = open(os.environ["treeMenu"]).read()
tree_raw = re.sub(r"^\s*//[^\n]*(\n|$)", "", tree_raw, flags=re.M)
tree_raw = re.sub(r",(\s*[}\]])", r"\1", tree_raw)
menu = json.loads(tree_raw)
have = set(os.listdir(os.path.join(os.environ["omarchyPath"], "bin")))
have |= set(os.listdir(os.path.join(os.environ["vm"], "sw", "bin")))
# A fourth (#2351): install.phone's dim probe asks whether Phone is installed, by
# the command only its app has. The dim check below holds it to that package.
not_invocations = {
    "omarchy-emacs",
    "omarchy-webapp-handler",
    "nixarchy-plugin-browser",
    "omarchy-android-control",
}

missing = {}
for key, row in menu.items():
    for field in ("action", "when", "disabled", "checked"):
        for cmd in set(re.findall(r"\b(?:omarchy|nixarchy)-[a-z0-9-]+", str(row.get(field, "")))):
            if cmd not in have and cmd not in not_invocations:
                missing.setdefault(cmd, []).append(key)

if missing:
    sys.exit(
        "these menu rows name a command that does not exist:\n  "
        + "\n  ".join(f"{c} <- {' '.join(sorted(k))}" for c, k in sorted(missing.items()))
        + "\nAn Omarchy bump removed or renamed it, or a rename here did; the "
        "rows still draw and do nothing when chosen."
    )
print(f"all {len(menu)} menu rows name commands that exist")

# ---- packaged apps dim on the command their package installs --------------
# An Install row dims when its `disabled` probe's `command -v <binary>`
# succeeds, and <binary> is supposed to be the app package's meta.mainProgram.
# For `ours` apps that package is not in plain nixpkgs, so a probe that asks
# only pkgs finds nothing and falls back to the app id -- `command -v zen`
# for a package whose only binary is zen-beta -- and the row never dims on a
# machine that HAS the app. $oursBinaries (tests/options.nix) carries the
# binary each `ours` package really installs, read off the flake's own
# packages, so this compares what the menu probes against ground truth.
#
# A row upstream's own menu lacks is dropped by the generator, so it has no
# probe to check: only the pin's menu may excuse it, never our own (#2351).
wrong = []
checked = 0
for pair in os.environ["oursBinaries"].split():
    row_id, binary, app = pair.split("=")
    if row_id not in upstream_ids:
        print(f"{row_id}: not in this pin's menu, nothing to dim")
        continue
    checked += 1
    action = menu.get(row_id, {}).get("action")
    if action != f"nixarchy-app-enable {app}":
        wrong.append(f"{row_id}: runs `{action}`, not `nixarchy-app-enable {app}`")
    disabled = str(menu.get(row_id, {}).get("disabled", ""))
    if f"command -v {binary} >" not in disabled:
        probed = re.search(r"command -v (\S+)", disabled)
        wrong.append(
            f"{row_id}: dims on `{probed.group(1) if probed else '(nothing)'}`, "
            f"but its package installs `{binary}`"
        )
if wrong:
    sys.exit(
        "these Install rows do not enable their app, or dim on a command its "
        "package does not install, so never on a machine that has it:\n  "
        + "\n  ".join(wrong)
    )
print(f"all {checked} packaged apps' rows dim on the command they install")

