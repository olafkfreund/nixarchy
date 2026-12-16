# pkgs/: lessons

Shell and Nix traps, the reasoning behind them and the check table, moved verbatim from `pkgs/AGENTS.md` (#2302). The rules an edit needs are in that register.

## Intent

Omarchy's source is packaged, not reimplemented. `OMARCHY_PATH` points at it in
the store and only the distro-coupled scripts — the ones that run `pacman` — are
replaced or shimmed. Tracking an upstream release is a source bump, not a
re-port, and that property is worth more than any individual fix.

| path | what it is |
|---|---|
| `omarchy/` | the vendored tree, its patches, and `nix-bin/` — the replacements |
| `omarchy/nix-bin/` | commands that replace an Arch-coupled upstream one |
| `omarchy/skills/` | what an agent on a nixarchy machine reads |
| `apps/` | packages with no nixpkgs equivalent |
| `doctor.sh`, `verify.sh`, `review.sh` | scripts spliced into derivations at build time |
| `explain.sh` | reads a Nix failure and says what it is, in the user's vocabulary |
| `box.nix`, `microvm.nix` | the container and guest runners |
| `rebuild-panel/` | the one Quickshell panel whose source is here, not an input |

**Why `rebuild-panel/` is here and every other panel is a flake input.** The
eight panels nixarchy installs (`nixarchy.pkg`, `.podman`, `.distrobox`,
`.herdr`, `.microvm`, `.devenv`, `olafkfreund.gitlab-pipelines`,
`.github-actions`) each come from their own repository, copied into place by a
`runCommand` in `modules/home.nix`. That is the right shape for a panel that
drives a tool: the tool has its own release cycle and the panel follows it.

`nixarchy.rebuild` (#765 PR 5) drives *this repository's* `nixarchy-apply
--detach`, and the two are one contract: the unit's name, `RemainAfterExit`,
and the properties `nixarchy-rebuild-state` reads. Split across two repos,
nothing asserts both ends and a skew is a panel that shows the wrong state
with both sides green. Here, `checks.qml` parses it and
`checks.apply-staging` tests its state mapping against the very script that
starts the unit. Follow this only for a panel that is inseparable from
something here; take a flake input otherwise.

## The trap that has cost the most here

**`writeShellApplication` prepends `runtimeInputs` to the caller's PATH.** A
declared command beats a PATH stub. An undeclared one can work on the developer's
machine and fail elsewhere; no build catches that, and the script may report
whatever it concludes from the failure instead of "missing command".

`doctor.sh` carries the canonical example in a comment on its `runtimeInputs`:
without a declared `vainfo`, a machine without it on PATH reports "no VAAPI
driver answered" rather than "vainfo is missing". It ran during development
because the author's PATH happened to supply it.

Before adding a command to any script here, add it to that derivation's
`runtimeInputs`. If the script parses JSON, that means `jq` — reaching for `sed`
on JSON is how a check starts confidently reporting wrong things the first time
nix reformats a file.

## `writeShellApplication` also sets `errexit`

The `runtimeInputs` trap above is the expensive one. This is its sibling, and
it cost an hour here: the wrapper is `set -o errexit -o nounset -o pipefail`,
so a script that runs fine as `bash pkgs/thing.sh` can die at the first
command substitution once it is packaged.

`nixarchy explain -- <command>` did exactly that. `err=$("$@" 2>&1)` captures
the output of a command that is failing — that is the entire point of the
form — and under `errexit` the script exited there, before printing anything,
with the wrapped command's status. Which reads as the tool never having run.
`err=$("$@" 2>&1) || status=$?` is the fix; a script's own `set -uo pipefail`
does **not** turn `errexit` back off.

The general shape: **anything that deliberately runs a failing command has to
say so at the call site.** And a script whose whole job is to be handed
failures is one where every path is that path — so exercise the packaged
binary, not the source file. The bug survived a green check suite because
every assertion fed the script on stdin, and stdin never fails.

## A long build phase is one indented string, and it strips one indent

`pkgs/omarchy/default.nix`'s `installPhase` is a single `'' ... ''` string, and
Nix removes the *smallest* indentation shared by every line in it, once, for
the whole string. One line anywhere with less indent (a multi-line
`--replace-fail` argument sitting at four spaces) means everything else keeps
sixteen. So a heredoc added at the phase's usual depth fails twice: its
`EOF` is never at column 0, so it never ends, and inline Python gets
indentation it did not ask for (#764). Put anything more than a line or two of
code in its own file beside `default.nix`, as `check-logo.py` and
`nixarchy-plymouth-frames.py` are, and call it with `python3 ${./file.py}`.
That also avoids escaping `\n` and `${` inside the string.

**Counting columns of the banner art counts bytes in the builder.** Every block
glyph is three bytes of UTF-8, and the sandbox's locale is C, so `awk
length()` and `wc -c` read an 87-column banner as roughly 250. Count
characters (`len()` in Python with `encoding="utf-8"`).

**A clean `bash -n` on the phase proves nothing about one `--replace-fail`'s
quoting.** In #1793, a multi-line `--replace-fail "$(printf '%s\n' '…' '…')"`
lost the `'` that closed its last line. A `'` further down the phase closed it
instead, so the extracted `installPhase` passed `bash -n`. The build then
failed on a *different* substitution, whose pattern had swallowed every
command in between. To see what a substitution really receives, put its lines
after `substituteInPlace() { for a in "$@"; do printf '[%s]\n' "$a"; done; }`
and run them. Each argument prints in brackets, and a misplaced quote is
visible at once. Extract the phase with `nix derivation show <drv> | jq -r
'.derivations // . | to_entries[0].value.env.installPhase'`.

## `writeShellApplication`'s bash has no `compgen`, and an `if` hides that

The shell it wraps is nixpkgs' plain `bash`, not `bashInteractive`, and that
build has no programmable completion, so `compgen` does not exist. A script
that works in your terminal fails when packaged. Inside an `if`, the failure
does not even stop the script under `errexit`: `if compgen -G "$dir/*"` reads
"command not found" as a false condition. #762's volume guard did exactly that,
so it let every case through, and only the check saw it. Use a glob loop
(`for f in "$dir"/*; do [ -e "$f" ] && ...`) or `find`. The same goes for any
builtin you learned in an interactive shell: run the packaged binary, not the
source file.

<a id="a-rebuild-built-whatever-branch-the-checkout-was-on"></a>
## A rebuild built whatever branch the checkout was on (#1037)

`nixarchy-apply`, `omarchy-update` and `autoUpdate` all build
`programs.nixarchy.flake`, whatever branch it has checked out. On a machine
where coding agents share the config checkout, that is how an unmerged,
unpushed branch was switched onto a live desktop, twice
(olafkfreund/nixos_config#2052). `branch-guard.nix` is the one answer all
three ask first, so they cannot disagree:

- the default branch is `refs/remotes/origin/HEAD`, else `main`. It is read
  from local refs only, because apply runs offline;
- it proceeds on that branch, or on a HEAD detached exactly at
  `origin/<default>` (nixos_config#2056's rule, so both tools give one
  checkout the same answer);
- it proceeds with no remote, outside a git checkout, or for a flake
  reference that isn't a directory;
- `ALLOW_BRANCH_DEPLOY=1` is the override, the same name nixos_config uses.
  **Not** `apply --yes`: the rebuild panel runs `apply --detach --yes` every
  time, so `--yes` would pass straight through.

**Where each caller asks, and why there:**

- `apply`: **after** its read-only modes (`--status`, `--json`, the journal
  follow), which must still answer on a branch, and **before** the first
  write, so a refusal leaves the checkout untouched. Not in the `--detach`
  parent: the panel starts that and ignores its output, so a refusal there
  would start no unit and the click would do nothing (#1033's defect). The
  unit refuses instead, which the panel shows as a failed rebuild, and
  `ALLOW_BRANCH_DEPLOY` is forwarded into it.
- `omarchy-update`: before the #356 writability prompt, so it never offers
  to `chown` a checkout it is about to refuse.
- `autoUpdate`: before `nix flake update`, so a refused run doesn't move the
  lock on somebody's branch either. It calls the helper **by store path**,
  because `tests/options.nix` runs that script under a `PATH` of its own.

**`-c safe.directory` is belt and braces, not the thing that makes root
work.** `modules/nixos.nix` already trusts `programs.nixarchy.flake`
system-wide, so root's git reads the user-owned `/etc/nixos`. The `-c`
covers a `NIXARCHY_FLAKE` pointed somewhere the system config doesn't name,
and reaches only the helper's own git calls.

## Tests

| check | covers |
|---|---|
| `omarchy` | the tree builds, and the README's counts still match it |
| `omarchy-runtime` | the replaced commands run |
| `patched-files` | every `--replace-fail` patch still applies |
| `etc-overlay` | the 40 files of upstream's `/etc` tree are each classified in `data/etc-overlay.nix` — the rows classed `installed` are what `modules/nixos.nix` puts in `/etc`, and the manifest is where "ignored on purpose" is written down for the rest |
| `doctor-graphics` | the doctor's GPU rules, against fixture machines |
| `doctor-ldd` | the doctor's dynamic-link check, against binaries built broken |
| `dashboard-clock` | the install dashboard against a rewound clock |
| `explain` | the error explainer, against errors produced inside the check |

## Why the install phase says so little

These sections were inside `pkgs/omarchy/default.nix`'s `installPhase`,
which is one shell string handed to `execve`. At 127,703 bytes it was
2,181 from `MAX_ARG_STRLEN`, and 54% of it was explanation -- so #948's
approved work was refused for want of 2 KB (#997). Root `AGENTS.md` §7
already says long blocks move here and leave a `# Why:` pointer; this is
that, applied to the ten largest.

**`checks.install-phase-budget` now says when to do it again.** It fails once
the phase passes **123,000** bytes: 8,058 short of the 131,058 a value can
have (`MAX_ARG_STRLEN` 131,072, less `installPhase=` and its NUL), so red
means tidy up, not a broken build. It measures only this phase, and it
retires itself, failing with a message that says so, if the package ever
moves to `__structuredAttrs`, which takes the phase out of the environment
and the limit with it. The budget is one line in
`tests/install-phase-budget.nix`.

## Keep the vendored Omarchy tree together

Upstream resolves everything through $OMARCHY_PATH, so the tree is kept
intact under share/ rather than being split across the FHS-ish outputs.
See default/hypr/bootstrap.lua, which builds its Lua package.path from it.

Copied wholesale minus dev-only directories, rather than as an allowlist
of the directories that look important. An allowlist silently drops what
upstream adds next -- and already did: the root icon.png/logo.txt that
omarchy-show-logo, omarchy-branding-about and omarchy-plymouth-set read,
one of which default/chromium/extensions/copy-url symlinks to.

<a id="cargo-system-libs-1722"></a>
## Rust packages under nixpkgs' system-library hook (#1722)

nixpkgs' cargo setup hook gained `cargoUseSystemLibs`, which links `*-sys`
crates against system libraries instead of vendoring them. A package that
does not list those libraries in `buildInputs` then fails with "not found"
(`zstd-sys`, `oniguruma-sys`). `pkgs/cargo-system-libs.nix` has been empty since
2026-11-13 (#1758); the `codex` (NixOS/nixpkgs@16b463698a) and `omp`
(NixOS/nixpkgs@43c51fe5d9) rows it carried are now history.
- **Gated**, so nothing rebuilds on a nixpkgs without the hook, or once it
  carries the fix: the result is then `prev.<name>` itself, the same
  `drvPath`.
- **A dependent that names the carried package by store path is carried
  too.** nixpkgs' `codex-acp` execs `codex`, and nixi's Home Manager module
  pins `pkgs.codex-acp` from the user's plain pkgs, so the carry also returns
  `codex-acp` and `modules/home.nix` re-points nixi's `codexAcp` at it. That
  path was missed until the bump's closures were built (#1731): search every
  closure for the package's name, not only its direct consumers. A module
  cannot set `nixpkgs.overlays` instead, as VM tests make it read-only.
- **Add a row** to `needs` when another package breaks the same way, with
  the upstream commit as a comment, and update case H in
  `tests/cargo-system-libs.nix`.
- **Drop a row** when the review shows `dead`: delete it from `needs`. The
  three consumers (`modules/apps.nix` twice,
  `modules/microvm/templates/agent-claude.nix`) read `carried.<name> or
  pkgs.<name>`, so they fall back by themselves; the `codex-acp` entry and the
  nixi wrapper in `modules/home.nix` stay, dormant behind
  `status.codex == "needed"`.
- **Full retirement** (optional, not triggered by an empty table): delete the
  file, the `overlays.default = lib.composeExtensions …` composition in
  `flake.nix` (back to the plain overlay), the `review.sh` block (its
  `if [ -f … ]` gate keeps a forgotten one silent),
  `checks.cargo-system-libs` with its fixtures, `build.yml`'s required `carry`
  job (the owner's change, root `AGENTS.md` §11), and **revert the four
  consumer sites** (the fourth is nixi's `package` default in
  `modules/home.nix`) — or every machine fails to evaluate on the missing
  file.

## Shell moved out of a Nix string keeps its quoting, not its interpolation (#1760)

Two traps from moving quattro's user-file edits (#1760) out of `installPhase`
into a sourced `quattro-user-files.sh`, which the phase's size budget forced
(`tests/install-phase-budget.nix`):

- **`${placeholder "out"}` inside a single-quoted replacement was expanded by
  Nix.** Written as plain shell, `'. $out/share/...'` ships the literal text
  `$out`, and the patched script sources a path that does not exist. Close the
  quote around it (`'. '"$out"'/share/...'`) and check the built script names
  the store path.
- **A single quote ends a single-quoted `--replace-fail` argument**, Nix string
  or not. A GVariant compare (`"'Yaru"*`) written inside one broke the whole
  build with `syntax error near unexpected token '('`. Strip the quotes from
  the value first (`tr -d \\047`) rather than matching them.
