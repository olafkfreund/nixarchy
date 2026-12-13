# pkgs/

The Omarchy tree as a derivation, the commands this repository writes itself,
and the packages nixpkgs does not carry.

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

## Patching upstream

Everything is patched with `--replace-fail`, so an Omarchy bump that rewords a
line a patch depends on **fails the build** rather than quietly restoring Arch
instructions. Only `SKILL.md` and `contributing.md` are replaced outright, where
the guidance is wrong here rather than merely misspelt.

**`--replace-fail` cannot see that it matched your own text.** One
`substituteInPlace` call applies its replacements in order, to the file as the
earlier ones left it. So a pattern can also match text an earlier replacement in
the same call inserted. In `quattro-user-files.sh`, the agent-instructions guard
inserts `exec omarchy-launch-config-editor` and later targets that same line.
When quattro renamed upstream's call to `omarchy-launch-editor` (#1823), the
later pattern kept matching our inserted copy. The build stayed green and
upstream's real `--edit` exec went unguarded; only `checks.agent-instructions`
saw it. When a later pattern repeats an earlier insertion, anchor it on
upstream-only context, or check the built file for the line you meant to change.

CI additionally asserts that no skill code block contains a `pacman`, `yay`,
`/usr/share/omarchy` or Arch-debuginfod line. Prose may contrast with Arch on
purpose; a fenced block is what an agent copies.

<a id="hyprforge-s-hook-lives-in-the-store-hyprland-lua"></a>

### Hyprforge's hook lives in the store hyprland.lua (#1059)

Hyprforge saves to `~/.config/hypr/hyprforge.lua` and expects
`~/.config/hypr/hyprland.lua` to load it. Its Connect button adds one optional
`require` there. nixarchy's session never reads that file: `modules/nixos.nix`
starts Hyprland with `--config` on the store's `config/hypr/hyprland.lua`. So
on nixarchy, Connect alone saves settings that vanish at the next login.

The same line therefore goes into the store file, after
`require("hypr.autostart")`, the place Hyprforge itself picks:

- **It is optional.** `require_optional.module` is Omarchy's own helper, and a
  machine that never opened Hyprforge has no file, so nothing changes.
- **It is Hyprforge's exact text**, so a new home's seeded copy reads as
  connected and the banner never shows. An existing home keeps its older
  seeded copy (the seed never overwrites). There Connect still offers itself,
  and clicking it edits a file the session ignores, which is harmless.
- **It is per-system, not per-plugin.** Turning Hyprforge off leaves a saved
  `hyprforge.lua` applied until it is deleted, as upstream's Connect line
  would.

`checks.session` writes the file and reads the option back through
`hyprctl`. That is the only layer that can see "saved but never loaded" (§2).

<a id="layouts-load-point"></a>

### Layout settings load after looknfeel (#1596)

`~/.config/hypr/layouts.lua` is an optional file for layout settings. The store
`config/hypr/hyprland.lua` gets one `require_optional.module("hypr.layouts")`
line directly after `require("hypr.looknfeel")`, so layout settings can
override looknfeel's.

- **It is in the store file, not `autostart.lua`.** The session runs the store
  `hyprland.lua` through `--config`, so without this hook downstream had to
  take over `autostart.lua`, a file the user is meant to edit
  (nixos_config#2686).
- **It is optional.** A machine with no `layouts.lua` is unchanged.
- **Load order:** `looknfeel` < `layouts` < Hyprforge < toggles. Only the first
  `<` is measured; the rest follows from require order.
- **Coexistence:** a user's own `~/.config/hypr/layouts.lua`, written for their
  own Hyprland session, is now also loaded by the Omarchy session. Their own
  session is unaffected.
- **A fresh home's seeded `hyprland.lua` carries the line too.** An existing
  home keeps its older seeded copy, as with Hyprforge's line.

`checks.session`'s two-stage probe measures the first `<`: looknfeel sets
`general:border_size` to 5, then `layouts.lua` sets 9, and the read must be 9.

<a id="omarchy-restart-shell-waits-for-the-old-shell-to-be-gone-953"></a>

### omarchy-restart-shell waits for the old shell to be gone (#953) (retired in v4.0.5)

**Retired 2026-10-18.** v4.0.5 waits for the old shell itself: it kills with
`timeout 30`, waits up to 30 s on `quickshell list -a -j`, then launches with a
60 s readiness deadline. The patch and both knobs
(`OMARCHY_SHELL_EXIT_TIMEOUT`, `OMARCHY_SHELL_READY_TIMEOUT`) were deleted, and
`checks.shell-restart-race` now guards upstream's wait. What follows is history.

A CARRIED patch, not reported upstream (the owner's decision). Upstream stops
the running shell with:

```sh
while timeout 5 quickshell kill -p "$CONFIG_DIR" --any-display >/dev/null 2>&1; do :; done
```

Its comment promises that a kill "only returns once it has fully exited, so the
no-duplicate launch below can't race a dying shell". `timeout 5` breaks that
whenever teardown is slow:

- a plugin-heavy shell measured about 14 s;
- one in the middle of a plugin hot-reload, which a Home Manager switch that
  swaps a plugin folder starts, stalls for 8–30 s.

So the client gave up, the relaunch ran beside the dying shell, the new one
printed "already running" and exited, and then the old one finished. On p620
on 2026-09-29 that meant no shell and no bar for 17 minutes. Upstream's own
readiness poll, about 12 s, then gave up too, so nothing recovered.

Two `--replace-fail` edits fix it:

- **The exit wait.** Loop while `quickshell list -p "$CONFIG_DIR"` still names
  an instance, re-issuing the kill, bounded by `OMARCHY_SHELL_EXIT_TIMEOUT`
  (60 s). Past the bound, say so and exit 1 **without** launching, because a
  second shell beside a live one exits by construction. The list output is
  captured and matched, never piped into `grep -q`
  (tests/AGENTS.md#a-pipe-into-grep-q-can-fail-because-grep-matched).
- **Readiness.** A deadline of `OMARCHY_SHELL_READY_TIMEOUT` (60 s) instead of
  20 attempts, because a fresh plugin-heavy shell takes 30–60 s to answer IPC.

**When to drop it:** once upstream waits for the old instance itself.
`checks.shell-restart-race` runs upstream's unpatched script as its negative
control, and goes red when that script stops ending with zero shells. That red
is the signal, not a regression.

<a id="omarchy-menu-close-never-starts-dictation-1070"></a>

### omarchy-menu close never starts dictation (#1070)

A CARRIED patch. Upstream's `omarchy menu close` is
`exec omarchy-shell shell hide omarchy.menu`, which reaches the enabled
clone's `close()`. nixarchy-menu (on by default) turns `close()` into the
hotkey's second tap: with voice on, that starts dictation rather than
closing. A script that closed the menu -- `checks.session`'s own #1069 probe,
and any user script calling `omarchy menu close` -- started a recording. p620
was measured in exactly that state (voice on) on 2026-09-29.

The fix asks the menu to dismiss itself first, over IPC, and only falls back
to upstream's `hide` when there is no `dismiss()` to answer:

```sh
if [[ $(omarchy-shell shell call omarchy.menu dismiss "{}" 2>/dev/null) == ok ]]; then exit 0; fi
exec omarchy-shell shell hide omarchy.menu
```

**The `call` reply rule (read from `omarchy-shell`/`shell.qml`, not
guessed):** `shell call` exits 0 far more often than it fails. It answers the
string `"unknown"`, still exit 0, when the target plugin has no such method --
which is the stock menu's state, since only nixarchy-menu defines `dismiss()` --
and `"error"`, also exit 0, when the method throws.
Raw `qs ipc` exits 0 for its `Target not found.` / `Function not found.`
literals for the **IPC handler's** functions, never the plugin's; the
`omarchy-shell` wrapper turns those replies into exit 1. A connection failure
or timeout is nonzero from `qs` itself. So the patch matches the
**reply**, not the exit status: a `call … || hide` fallback would never fire
for the cases it needs to catch (`unknown` from the stock menu, `error` from a
throwing `dismiss()`, both with a perfectly good exit 0).

`tests/menu-close.nix` stubs `omarchy-shell` to prove the call-before-hide
order and the reply match, for both an enabled and a stock menu.
`tests/session.nix`'s #1069 probe is the only layer that pins the real `qs`
reply format this depends on.

**When to drop it:** never, unless upstream grows an explicit close verb of
its own, distinct from hide.

<a id="the-menus-own-bugs-1305"></a>

### The menu's own bugs (#1305)

CARRIED, until omacom/omarchy fixes them. Three `--replace-fail`
substitutions in `pkgs/omarchy/default.nix`, written against the tree after
the #1301 `MenuModel.js` substitution. The
replacement text lives in `pkgs/omarchy/1305-menu-*.js`, because a multi-line
argument inside the `installPhase` string re-flows the whole phase under
`nix fmt`.

- **Bug 1: Right ran rows.** In `Menu.qml` the Right arrow shared Enter's
  branch, so on an action row it ran the action (Shutdown is Super+Escape,
  Up, Right), and in a select or input prompt it picked the row or submitted
  half-typed text. The guard is the branch's first statement and tests "not
  Enter", so it holds on quattro's `readingKey` line too, where the physical
  Left key arrives as Right. Right now opens a submenu or follows a link and
  is otherwise left unhandled. Drop it when upstream restricts Right.
- **Bug 2: a displaced prompt hung its caller.** `openDmenu` and
  `openExistingMenu` dropped the pending `doneFile` without writing it, so
  `omarchy-menu-select` and `-input` waited for ever. Both now call
  `releaseDisplacedRequest()` first, which writes the file empty (the caller
  exits 1, as for Escape). The write goes through
  `Quickshell.execDetached(["sh", ...])` with the path as an argument, not
  `resultProc`, because one `Process` ignores a new command while it runs.
  `omarchy-menu-images` is not covered: it waits on `image-selector`. Drop it
  when a shipped release contains upstream PR #9031.
- **Bug 3: partial overrides blanked rows.** `normalizeItem` fills every key
  before `mergeMenuSources` copies all of them, so a file stating only
  `label` blanked the action. `parseMenuJsonc` now records `statedKeys`
  (filtered to keys `normalizeItem` returns), and the merge copies only those
  onto an id an earlier source defined. `normalizeItem` is untouched because
  #1301 changes it. Drop it when upstream merges stated keys only;
  `modules/apps.nix`'s full-row merge is then redundant (follow-up).
- **Not carried:** the early summon (upstream #14053, PR #15519, open);
  inline `//` in the menu file, `summon <alias>` ignoring `when`, one shell
  for every guard and a power-profiles provider that is not volatile (report
  only, drafts in the spec's appendix); search ancestors (a feature request);
  PageUp and AltGr/IME (fixed on quattro, which stable gets at its next bump).

nixarchy-menu and nixi import this same patched `MenuModel.js` through
`modules/home.nix` (#1314), and `checks.menu-model-merge` runs the harness on
all three.

Checks: `checks.menu-model-merge` (node over the built `MenuModel.js`) and
`checks.menu-keys` (the real `Menu.qml`, headless; see `tests/AGENTS.md`).

<a id="the-menu-fits-its-widest-label-1339"></a>

### The menu fits its widest label (#1339)

CARRIED, not filed upstream (the owner's call). Upstream sizes the card to a
fixed `Style.space(300)` (520 for two menus, `dmenuWidth` for a prompt), so a long label
is cut off. One `--replace-fail` substitution in `pkgs/omarchy/default.nix`
rewrites the single `cardWidth` line of `Menu.qml`. It runs
after the #1301 patch and the #1305 substitutions on the same file. Upstream
has rewritten that line twice, so there is one replacement file per shape:
`1339-menu-fit-width-155.qml` for the `wideMenus` table (the tag) and
`1339-menu-fit-width-menuwidths.qml` for the `menuWidths` map (quattro
d10a208, #2184). A shape no pin has any more is deleted, because the
`installPhase` has a byte budget. They are files because a
multi-line argument inside the `installPhase` string re-flows the phase under
`nix fmt`.

- **The floor is upstream's width.** That includes a caller's own `--width`:
  `omarchy-menu-keybindings` asks for 800 and keeps it. The new line wraps
  upstream's own expression, verbatim, in `Math.max(…, <upstream>)`, so a menu
  of short labels is exactly as wide as before.
- **The cap is a fixed `Style.space(640)`, and it limits the fitted width
  only.** A caller's width above it passes through. The card also stays inside
  `panel.width - Style.gapsOut * 2`, as upstream's did. There is no option for
  the cap.
- **It only grows, within one request.** `fitWidth` never shrinks because of
  `Math.max(fitWidth, …)`, so typing a filter does not make the card jump. A
  search can still widen it, because it can add longer rows from submenus.
- **It starts again at each request and on menu navigation.** `fitWidth` resets
  on `requestSerial` (both open paths bump it before the rows are rebuilt, so
  a re-summoned menu or a second prompt starts from the floor) and on
  `activeMenu`.
- **`layoutSerial` is the hook.** `onLayoutSerialChanged` fires whenever the
  displayed rows are rebuilt, so `displayModel` holds the rows now shown. It
  measures every label with a `TextMetrics` that copies the row label's font
  (`root.fontFamily`, `Style.font.heading`, `Font.Medium`), and adds the row
  chrome.
- **Do not read the delegates' `implicitWidth`.** A `ListView` instantiates
  only the visible rows, so the widest label can be off screen and the card
  would resize as the user scrolls.

Drop it when upstream sizes the card to its labels.

Checks: `checks.menu-keys` (3a to 3f: short labels keep the base width, a long
label reaches the cap, a filter does not shrink it, the next menu starts from
the base again, a `--width 800` prompt keeps 800, and a short prompt after a
long one returns to the base). With the substitution removed, 3b, 3f and the
width half of 3c fail.

<a id="launch-browser-refuses-to-launch-itself-1342"></a>

### omarchy-launch-browser refuses to launch itself (#1342)

CARRIED, not filed upstream. One `--replace-fail` substitution in
`pkgs/omarchy/default.nix` puts a guard in front of the `--help` probe in
`omarchy-launch-browser` (Omarchy v4.0.5): if the resolved `browser_exec` is
`omarchy-launch-browser` itself, it sends a critical notification and exits 1.
The text is `pkgs/omarchy/1342-launch-browser-self-call.sh`, a file because a
multi-line argument inside the `installPhase` string re-flows the phase under
`nix fmt` and every path costs bytes of `checks.install-phase-budget`. The
anchor is the `if` line after `browser_exec=$(...)`, not the assignment, which
the path loop rewrites.

- **What it guards.** A 4.0.4 session that meets 4.0.5's
  `hyprland-mimeapps.list` resolves the default browser to an entry whose
  `Exec` is the launcher, so the launcher called itself without bound.
- **4.0.5 never reaches it on the normal path.** `omarchy-cmd-default-browser`
  resolves a real browser there; the guard is for the upgrade window.

Drop it when no supported upgrade crosses from a launcher without
`omarchy-cmd-default-browser`.

Check: `checks.launch-browser-self-call` (the built launcher exits 1 after one
call; with the guard deleted by `sed` the same fixture recurses to its cap).

<a id="display-text-size-on-a-managed-config-948"></a>
### `display text size` on a config it cannot edit (#948)

`omarchy display text size N` edits the terminal configs with `sed -i`. On Arch
those are ordinary files in `$HOME` and it works. Here they can be Home Manager
symlinks into the store, and sed dies with

    sed: couldn't open temporary file /nix/store/sedXXXXXX: Read-only file system

while the shell and GTK sizes still apply -- a partial result and an error
nobody can act on. Ours rather than upstream's: the port made the files
read-only. Same discriminator as #963 and #982.

**Two fixes that look right and are not.** `sed --follow-symlinks` writes to the
store target, which is equally read-only -- upstream's kitty branch already does
this and it does not help. And letting `sed -i` replace the symlink with a real
file appears to work while quietly taking the file out of Home Manager's
management, so the next rebuild fights it. That is worse than the error.

**The guard is its own file**, `pkgs/omarchy/text-size-managed-guard.sh`, spliced
in with `--replace-fail`. Inline was tried first and refused: the install phase
was 1,910 bytes from `MAX_ARG_STRLEN` (#997), and the failure said only
"Argument list too long". A path costs about 60 bytes; the block cost 1,630.

**There is no nixarchy option to name in the message.** nixarchy *seeds* these
files and never manages them, so on a stock machine they are real files and the
existing edit works. They are symlinks only where the user manages them
themselves, so the message points at wherever they declare it rather than
inventing a `programs.nixarchy.*` that does not exist.

<a id="the-tree-a-restarted-shell-runs-982"></a>
### The tree a restarted shell runs (#982)

`omarchy-restart-shell` relaunches through `hyprctl dispatch exec_cmd`, and
Hyprland spawns that child with **its own** environment, fixed at login. So a
rebuild changed `OMARCHY_PATH` and a restart still came up on the old tree:
generated menu data only took effect at the next re-login, which is how #961's
Ask aliases shipped and were invisible on razer.

The script already read the session's `OMARCHY_PATH` for the **kill**, under a
comment noting that the user manager receives Hyprland's environment at session
start. That read was used for the kill and discarded for the launch.

**The session value is not fresh either.** `environment.sessionVariables` reach
a login shell through `/etc/set-environment` and never reach a RUNNING user
manager, so `systemctl --user show-environment` answers with the login-time path
too. Measured on p620: `/run/current-system` said `h2qc3mkc...`, the user
manager said `rp5i87d4...`. That is why the patch reads the generated file.

**Only the launch changes.** The kill keeps the session value, because the
running shell registered under the login-time path -- killing by the new one
finds nothing and leaves two shells.

**Ours, though the script is upstream's.** On Arch `OMARCHY_PATH` is
`/usr/share/omarchy`: stable across upgrades, so inheriting a login-time value
is correct and free. The port made it a store path that moves every rebuild.
Third symptom of that one fact, after #963 and the workaround already at line 8.

<a id="the-browser-theme-policy-and-why-402-broke-it"></a>
### The browser theme policy, and why 4.0.2 broke it here

The theme accent stopped reaching the browser in 4.0.2. The session
check caught it: /etc/chromium/policies/managed/color.json was never
written, and wait_until_succeeds sat on it for the full 900 seconds.

4.0.1 wrote the policy inline from omarchy-theme-set-browser, as the
user, into whichever policy directories existed -- and the NixOS
module creates those four owned by browserThemeUser (the tmpfiles
rules in modules/nixos.nix) precisely so that unprivileged write
lands. 4.0.2 moved it into a new privileged helper, which sudo- or
pkexec-escalates to root, pins PATH to FHS directories that hold none
of install/mktemp/rm here, and installs color.json as root:root under
an /etc/sudoers.d rule naming a /usr/bin path. None of those three
exist on NixOS, so every path through it fails.

So the escalation goes and the write is the user's again, which is the
arrangement the tmpfiles rules already provide and the one that has
been shipping. Upstream is hardening against a `chmod a+rw` policy
directory writable by every account on the machine; ours is 0755 owned
by one named desktop user who is in wheel already, so routing the same
write through a NOPASSWD sudo rule would move it rather than restrict
it. Keeping upstream's shape -- root-owned directories plus
security.sudo.extraRules on the store path -- was considered and
rejected for that: it makes the module, the package and every VM user
agree on one path, and buys nothing this configuration does not have.

The PATH pin is kept rather than deleted, retargeted at the store, so
a hand-run `sudo omarchy-theme-set-browser-policy` still resolves its
coreutils. The color validation, the symlink refusal and the atomic
install are upstream's and untouched -- they are the half of 4.0.2
that does work here.

Moved here from `pkgs/omarchy/default.nix`'s install phase by #997, with a
`# Why:` pointer left at the code.

Other NixOS browser modules create root-owned policy directories even with
`browserThemeUser = null`. Existence is therefore not an opt-in: the caller
and writer skip non-writable roots. Otherwise every theme change reports a
browser retint failure on the default configuration. Canonical policy files
are checked against the writing user's uid, so an unchanged accent is a no-op.
`checks.theme-gnome-gtk` exercises the packaged caller and writer against both
read-only and writable directories, including a mixed set.

<a id="the-agent-skills-upstream-writes-for-arch"></a>
### The agent skills, which upstream writes for Arch

Agent skills. omarchy-provision-user symlinks every directory under
default/agents/skills/ into ~/.claude/skills, ~/.agents/skills and
~/.pi/agent/skills (upstream also does ~/.codex/skills; patched out
below, since Codex reads ~/.agents/skills and listed each skill twice),
so whatever is here is what an AI agent on this machine is told to do.
Upstream's are written for Arch: they point at /usr/share/omarchy, and
their decision framework answers "install a package" with `omarchy pkg
add`, a script this repo replaced with one that deliberately refuses.
Shipping them unchanged means an agent confidently doing imperative
things a rebuild then wipes -- the one failure mode that looks like
success.

The `omarchy` skill is renamed to `nixarchy`, so the skill an agent
loads is named for the system it is actually on, and a new `nixos`
skill owns packages and system changes. `diagnose-crash` keeps its
name: bin/omarchy-agent-crash reads that path literally.

SKILL.md and contributing.md are replaced outright -- their guidance
is wrong here, not merely misspelt -- while the rest are patched, so
an upstream edit to a line we depend on fails the build instead of
quietly shipping Arch instructions again.

The Default Agent menu, made to stop lying.

Upstream's tick is `[[ "$(omarchy-default-agent)" == "claude" ]]`
-- purely "you picked this". On Arch that is also "this is
installed", because picking installs it there and then. Here the
build is a rebuild, so the two came apart and the menu showed
Claude ticked beside a terminal saying `claude: command not found`.

Every agent's menu id is also the command it installs, which is what
lets one loop do all nine. --replace-fail, so a row upstream renames
stops the build rather than silently keeping the old meaning.

No backslash before the ampersands: substituteInPlace is a literal
string replacement, not sed, and escaping them put `\&\&` into the
JSON -- which parses as an invalid control character, not as a shell
`&&`. The jsonc is re-parsed at the end of this phase for that reason.

Moved here from `pkgs/omarchy/default.nix`'s install phase by #997: that phase
was 1,910 bytes from `MAX_ARG_STRLEN`, and 56% of its 129 KB was comments. The
code it explains carries a `# Why:` pointer back to this anchor.

### A patch needs its ledger row in the SAME change

`checks.bin-ledger` compares `data/bin-ledger.nix` against what the package
actually ships: a row is a claim that the shipped file differs from upstream's,
and the build decides whether it does. Add a `substituteInPlace` without a row
and it refuses:

    omarchy-shell: shipped as `patch` and has no row.

**This was missed three times in one session** -- `omarchy-shell` (#963),
`omarchy-display-text-size` (#948) and `omarchy-restart-shell` (#982, where a
`vendor` row had to become `patch`). Each time the check caught it, and each
time it caught it on `main` rather than on the branch, because the patch was
merged without waiting for the `omarchy` job.

So: **when you add or change a `substituteInPlace` in this file, edit
`data/bin-ledger.nix` before you commit.** The row says why this port diverges,
and it is the only place that answer is written down. `--seed` prints a
skeleton.

Two failure shapes, not one:

- **no row at all** -- a newly patched command;
- **a `vendor` row where the build now produces `patch`** -- a command that was
  vendored unchanged and has just started diverging. The message names both
  directions, and the second is easy to miss because the row exists.

### The first patch to `omarchy-shell` (#963)

`omarchy-shell` matched the running Quickshell instance by **config path**. On
Arch that is `/usr/share/omarchy` -- one stable path across upgrades, so the
match is correct and there is nothing to send upstream. Here it is a store path
that changes on every rebuild, so after a redeploy the caller holds the new one,
the running shell registered under the old one, and every IPC call misses. The
symptom is a plugin keybind that silently does nothing on a machine that looks
fine.

The replacement tries the caller's path **first**, so a machine that has not
rebuilt since login never reaches the new code, and falls back to
`qs ipc -i <instance>` resolved from `qs list --all`.

**Measured before it was written:** a stable symlink in front of `OMARCHY_PATH`
does not work. `qs` matches the path as given, not canonicalised, so the symlink
is a different string and finds nothing.

`--replace-fail`, like everything else here, so an Omarchy bump that rewords
that line fails the build rather than quietly restoring the store-path match.

### Aether's lockfile

Kept because the patch it describes came off at 4.29.9 and may have to go back
on, and because the shape generalises to any `buildNpmPackage` here.

Upstream's `frontend/package-lock.json` was out of sync with its
`package.json`, so `npm ci` — which `buildNpmPackage` uses, correctly, being
the only npm mode that installs exactly what is locked — refused outright:

    npm error `npm ci` can only install packages when your package.json and
    package-lock.json ... are in sync.
    npm error Missing: @emnapi/core@1.11.3 from lock file
    npm error Missing: @emnapi/runtime@1.11.3 from lock file

Those are optional native transitive dependencies npm omits when the lock is
generated on another platform. Regenerating needs a network, which a sandboxed
build has not got, so the corrected lock was carried as a patch, produced with
`npm install --package-lock-only` against the tagged source.

**The part worth keeping.** It was applied to the *source*, with
`applyPatches`, and not inside `buildNpmPackage` — because `fetchNpmDeps` reads
the lock from `src`. A patch applied within the package fetches against the old
lock and builds against the new one, which surfaces as a hash mismatch that
looks like a stale `npmDepsHash` and is not.

**How it retired, and why that took a day.** The patch stops applying when
upstream's lock changes, which is the notification working as designed — but it
fails during `nix run .#update`, which bumps every pinned app in one pass, so
the whole update looks broken rather than one app (#743). Before rewriting such
a patch, check whether it is still needed at all: run `npm ci` against the new
tag's unpatched lock, and against the old tag's as a control. Here the new one
succeeded and the old one failed with the error above, which is what a fix
being unnecessary looks like.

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

## The web-app keybinding upstream breaks, and the one-word fix

Upstream's bug, carried here because it breaks every web app keybinding
and the fix is one word.

`xdg-settings get default-web-browser` does not read the mime database
when $BROWSER is set. It takes $BROWSER as a command name and returns
the FIRST .desktop under ~/.local/share/applications whose Exec matches
it -- and a Chrome user has one of those per installed web app, all
reading `Exec=google-chrome-stable --app-id=...`. So on a machine with
`export BROWSER=google-chrome-stable` in its shell rc, this returns
whichever PWA sorts first. Observed on a real host: it answered
`chrome-aamlbainilhgmgbgbgcbcihnfgcnkgbd-Default.desktop`, which is
Lidarr. That matches no arm of the case above, so every web app fell
back to chromium -- a browser the user was not logged into -- and Email,
Calendar and the rest opened nothing they recognised.

Upstream already knows: omarchy-launch-browser, omarchy-default-browser
and omarchy-remove-browser all guard the same call with `env -u BROWSER`.
omarchy-launch-webapp is the one place they missed, and it is the one
every SUPER+SHIFT web app binding goes through.

Not NixOS-specific -- it breaks the same way on Arch -- so it belongs
upstream, and --replace-fail is what makes this a loan rather than a
fork: when they fix it, this line stops matching and the build fails,
which is the reminder to delete it.

## chromium-browser.desktop is renamed on three more paths that name it

The same chromium-browser.desktop rename as omarchy-launch-webapp, on
the three other paths that name the file rather than launch it.

provision-user is the one that mattered. `xdg-settings set
default-web-browser chromium.desktop` exits 2 -- "one of the files
does not exist" -- under `set -euo pipefail`, so it aborted on the
line BEFORE the xdg-mime patch above, which is why that patch had
never once run on any machine. In a clean $HOME, against nixpkgs' own
entry:

  chromium.desktop          exit 2
  chromium-browser.desktop  exit 0

omarchy-default-browser names it twice and both halves were broken by
it: `omarchy default browser chromium` exited 1 having set nothing,
and the no-argument read fell through to printing the raw desktop id
instead of "chromium" -- which is the string the menu shows as the
current browser. omarchy-remove-browser only writes the fallback, and
its `|| true` swallowed the failure, so removing Chrome quietly left
the machine with a default browser that resolves to nothing.

## Chromium reads its flags through our launcher (#1491)

Omarchy configures Chromium through `~/.config/chromium-flags.conf`. Arch's
`/usr/bin/chromium` reads that file; nixpkgs' wrapper reads none. So for as
long as nixarchy shipped plain `chromium`, none of upstream's six flags
applied: no copy-url, yt-dlp or whatsapp-slim extension, and no
`--password-store=gnome-libsecret`.

`chromium-flags` (`chromium-flags.sh`, wrapped by a `symlinkJoin` in
`default.nix`) replaces `bin/chromium` and `bin/chromium-browser`. Each start:

- one flag per line, blank and `#` lines skipped, as Arch does;
- `/usr/share/omarchy/` becomes `$OMARCHY_PATH`, or
  `/run/current-system/sw/share/omarchy` outside the session. It is
  rewritten at read time rather than in the seeded file, because the seed
  never overwrites (`cp --update=none`), and every home seeded before this
  holds the `/usr` paths;
- every `--enable-features=` folds into one. Chromium keeps only the last,
  and nixpkgs' wrapper puts its own `WaylandWindowDecorations` first under
  `NIXOS_OZONE_WL`, so the fold adds that back;
- the caller's own arguments come last, so they win.

The native hosts: `omarchy-install-chromium-{copy-url,ytdlp}` wrote
`$OMARCHY_PATH/bin/...`, a store path, into each browser's
`NativeMessagingHosts/*.json`. The next update's garbage collection left the
manifest pointing at nothing. They are patched to `/run/current-system/sw/bin`,
and Home Manager's activation runs both at every switch, standing in for
upstream's `install/user/chromium.sh`, which nothing here runs. **Standalone
Home Manager has no `/run/current-system`, so the activation skips there.**
That is a known gap.

Checks: `checks.chromium-flags` (the launcher against a stub), and
`checks.session` (both manifests, the policy file, and headless Chromium
listing both extensions' service workers).

## Nothing may sed /etc/pam.d

Nothing may sed /etc/pam.d.

/etc/pam.d/sudo and /etc/pam.d/polkit-1 are symlinks into
/etc/static/pam.d, and GNU `sed -i` does not follow a symlink: it
writes a temporary file and renames it over the link, so the entry
stops being NixOS-managed and becomes a stale regular file holding a
copy of the stack. Two of the four scripts here do that on the way in
and two on the way out, and the way out is the one that fires unasked:
its guard is `grep -q pam_u2f.so /etc/pam.d/sudo`, which is TRUE on a
machine that enabled u2fAuth the NixOS way -- so Remove FIDO2 detached
the stack of a user who never ran Setup at all.

The edit was inert either way. It inserts a bare `pam_u2f.so`, and
every module NixOS names in these stacks is an absolute store path;
the detached file is then silently restored by the next rebuild. So it
read as a no-op that quietly broke /etc in between.

The functions go rather than being emptied, and their call sites are
replaced separately: `setup_pam_config` is then a single occurrence in
each file, so what is left is a one-line anchor that cannot be broken
by how this Nix string happens to be indented.
A range that stops matching deletes nothing, and the --replace-fail
below would then rewrite the header instead: check both ends.

## The SDDM greeter theme, and why it is not omarchy-refresh-sddm's copy

The SDDM greeter theme. Upstream installs this with omarchy-refresh-sddm,
which copies default/sddm/omarchy into /usr/share/sddm/themes -- a path
NixOS has no writable version of. Putting it in the package instead means
the greeter travels with the Omarchy release it came from, and
services.displayManager.sddm.theme = "omarchy" is all the module needs.

Without it SDDM falls back to its stock theme and the login screen is a
blue gradient with a placeholder avatar, which is the first thing anyone
sees of the system.
The boot splash. Upstream ships a complete Plymouth theme -- the script,
the logo and the progress assets -- and installs it with
`sudo cp -r ... /usr/share/plymouth/themes/omarchy` from
omarchy-refresh-plymouth. Nothing did that here, so boot.plymouth.enable
came up with NixOS' default theme and the one place a user cannot miss
was the one place that was not branded.

NixOS collects themes from boot.plymouth.themePackages by looking in
share/plymouth/themes, so putting it there is the whole of it.

## First-run must not enable NixOS user units

Upstream's first-run enables six units in one `systemctl --user enable --now`.
Some are absent on NixOS, so the command failed and first-run retried at every
login. NixOS already installs the units it needs with `wantedBy`, and first-run
runs after the graphical targets have started them. Enabling a linked unit
also writes a user-level link to that generation's Nix store path; it shadows
the current `/etc/systemd/user` unit and eventually dangles after GC.

The replacement script succeeds without calling systemctl. The package checks
that each known unit name still appears upstream before replacing the script;
it catches removals and renames, but a newly added upstream unit needs manual
review. Old generated links are cleaned during activation by the module;
user-authored units remain.

## The rest of the lock screen theme: track, bar, passphrase field and dots

And the rest of the theme: the progress track and its bar, the
passphrase field, the padlock beside it and the dot that stands for
one typed character.

None of the five carries a name or a mark, so unlike the wordmark
there is nothing to derive from upstream -- they are drawn, in
nixarchy-plymouth-chrome.py, in the Tokyo Night palette the
background already uses. Drawing rather than copying is the point:
"no Omarchy artwork is reachable from the boot splash" is not
satisfied by files that merely look different, and it is not
satisfied by upstream's files either.

They are generated here rather than committed as PNGs. Five binary
blobs in the tree are five things no diff can review and no one can
re-derive; a script is 200 lines that say why every number is what it
is. It costs one python3 and five magick calls in a build that
already runs both for the wordmark.

The sizes are not free. omarchy.script divides by 84 and 96 to scale
the lock against the entry field, and centres the bar in the track by
their size difference, so the lock keeps upstream's dimensions and
the bar is deliberately smaller than the box. See the script.

## A keep-loaded plugin lost its shell API the first time shell.json changed

A keep-loaded plugin (the Podman menu) lost its shell API the
first time shell.json changed, and read barConfig as null
until the shell restarted (#877). manifestHasKind tested
kinds with Array.isArray. A manifest read through a QML
property carries kinds as a Qt sequence -- length 2,
"menu,bar-widget", Array.isArray false -- so the plugin's
scoped API was recorded `no-menu`, re-checked as `menu` by
prunePluginApis against the plain-JS manifest, revoked for
the mismatch, and the plugin kept the destroyed object.
Confirmed on razer with log lines in a copy of shell.qml.

CARRIED, and meant to be dropped, like the #749 block above:
AGENTS.md section 11 puts Omarchy fixes upstream, and this is
carried only at the owner's request until it lands there.
Delete it the moment upstream reads kinds without
Array.isArray. The whole function is the needle, so a
reworded one fails this build. checks.manifest-has-kind runs
the result against a real Qt sequence.
printf, not a multi-line literal: pkgs/AGENTS.md#a-long-build-phase-is-one-indented-string-and-it-strips-one-indent

## `omarchy plugin remove` rebuilt every plugin twice and took the bar with it

`omarchy plugin remove` rebuilt every installed plugin TWICE,
leaving the bar gone for ~53 s on a machine with 40 of them
(#893). One removal starts two reloads: the watcher fires
once per deleted file and is debounced through
localPluginReloadTimer (150 ms), while the rescanPlugins IPC
the remove script sends afterwards calls reloadPlugins()
straight away. The second call lands mid-scan, sets
pluginReloadPending, and onScanFinished throws the half-built
first pass away ("Object or context destroyed during
incubation" x18) and repeats it. Sending the IPC through the
same timer merges the two into one reload.

CARRIED, and meant to be dropped, like the #877 and #749
blocks above: AGENTS.md section 11 puts Omarchy fixes
upstream, and this is carried at the owner's request until it
lands there. Delete it the moment upstream debounces the IPC.
The whole function is the needle, so a reworded one fails
this build.
printf, not a multi-line literal: pkgs/AGENTS.md#a-long-build-phase-is-one-indented-string-and-it-strips-one-indent

Quattro (from 2026-11, edge's pin since #1736) fixed it upstream
another way: the IPC's rescanPlugins is now an in-place rescan
that reloads nothing, and mid-scan it sets pluginRescanPending,
not pluginReloadPending, so it cannot discard a reload. The
block now applies only where the old function is present
(main's v4.5.0 tag), and goes when main moves past it.

## A layout-only shell.json save rebuilt every plugin and froze the bar

A layout-only shell.json save -- moving one bar icon --
rebuilt every panel, menu and overlay plugin, froze the bar
for 28-75 s on a machine with 52 of them, and flooded the
journal with ~99 IpcHandler re-registrations (#901).

Two causes. onShellConfigChanged fires pluginsChanged() -- the
"the set of plugins changed" signal -- for ANY save. And its
panel listener used to assign shell.panelEntries a fresh JS
array, which was an Instantiator's model: QML does not diff a
JS array, so every delegate was destroyed and recreated even
when the contents were identical.

The first cause is still fixed by the patch below (part A,
enabledPluginSignature). The second is now fixed by carrying
upstream's own fix (#1155, below) rather than by a patch here:
part B -- the samePanelEntries guard around
shell.panelEntries -- is retired.

CARRIED, and meant to be dropped, like the #749, #877 and
#893 blocks above: AGENTS.md section 11 puts Omarchy fixes
upstream, and this is carried at the owner's request until it
lands there. Delete it the moment upstream drops the
pluginsChanged() fan-out on every save.
printf, not a multi-line literal: pkgs/AGENTS.md#a-long-build-phase-is-one-indented-string-and-it-strips-one-indent

## Panel loaders survive a plugin change (#1155)

**Retired 2026-10-21** with the move to Omarchy v4.5 (#1405, 2cd3c23), which carries both upstream. What follows is history.

The Instantiator rebuilt every panel -- not just the changed
one -- because `#901`'s fix above only stopped the fan-out that
ANY save caused; a REAL plugin change still handed
`shell.panelEntries` a fresh JS array, which an Instantiator
cannot diff from the old one. Upstream's own measurement
(#13439): two OSDs running at once in 1 of 5 busy-session runs,
each registering its own IpcHandler and logging the same
"another handler is registered" warning #901 fixed for the
layout-save case.

Not p620's own duplicate-handler counts: those are bar widgets
(`Panel.qml` 45, `BarWidget.qml` 11, counted after one restart) --
one instance per monitor legitimately sharing a target, a
separate matter `checks.session`'s #1155 block excludes by
design (it never watches `entryPoints.barWidget`). `#958`
describes a similar symptom; this fix is not claimed against it,
only linked, because #958's own repro has not been re-run since.

`1155-panel-loaders-kept.patch` carries omacom/omarchy@0066ea216b
(#13439) verbatim, applied FIRST -- before every substituteInPlace
in `default.nix`, including the #901 block above. Not because the
two could not coexist in either order generally: with part B
retired, part A's anchors (`computePanelEntries`'s signature, the
`onShellConfigChanged` handler) are text neither patch touches, and
would survive either order. The real constraint is narrower: part
A's helper insertion sits immediately before
`function computePanelEntries() {` -- which is also upstream's own
patch's trailing context, on the hunk that replaces the
`panelEntries` property (hunk 2 of 4). Insert part A's helper
there first and that line is no longer where upstream's hunk
expects to find it right after the property it replaces, and
`--fuzz=0` refuses the mismatch. Applying 1155 first keeps that
context exactly as upstream wrote it, before part A ever touches
the file. Upstream moved the panel list from a plain array into a
`ListModel` synced in place (`syncPanelEntries`): an entry whose
plugin still loads the same way keeps its `Loader` across the
change; only a genuinely different entry set rebuilds.

Deleted by the quattro bump, which already has it. `--fuzz=0`,
so a reworded upstream block fails this build and says so.
`checks.panel-loaders` asserts the patched text and carries its
own negative control against the unpatched source.

## A notification its sender closed never left the screen

`CloseNotification` from the app that posted a notification only
forgot the shell's live reference (#1032). The popup row stayed,
and a critical one -- duration 0, so no timer -- stayed until
someone dismissed it by hand; the id was forgotten too, so the
sender could not replace it either. nixarchy-voice had already
stopped closing its own cards to work around it.

`902-notification-sender-close.patch` takes Quickshell's close
reason and, for `CloseRequested` only, removes the popup through
`removePopup`. So it is archived to history exactly as dismiss
and expire are: `removePopup` already states that rule ("leaving
the screen for any reason ... becomes the newest history entry"),
and `removePopupsByOriginalId`, which deletes, is for replacement.
`checks.session` sends a critical notification, closes it over
D-Bus, and watches its popup file move into `history/`.

CARRIED, and meant to be dropped, like the #901 patch above:
AGENTS.md section 11 puts Omarchy fixes upstream, and this is
carried at the owner's request until `omacom/omarchy` fixes the
same handler. `--fuzz=0`, so a reworded handler fails this build.

## Video and GIF desktop backgrounds, backported onto v4.0.4 (#1153)

**Retired 2026-10-21** with the move to Omarchy v4.5 (#1405, 2cd3c23), which carries both upstream. What follows is history.

`1153-owe-video-backgrounds.patch` squashes two upstream pull requests --
omacom/omarchy #6792 ("Add native video wallpaper support") and #12429
("Replace the shell's desktop video path with OWE") -- onto v4.0.4, so
nixarchy ships video and GIF desktop backgrounds and a video-aware lock
poster a full release ahead of carrying them for free. The owe package
(pkgs/apps/owe.nix) does the actual decoding and rendering; this patch is
what wires the shell, the background picker and the theme-set scripts to
hand it a path instead of drawing stills themselves.

Applied FIRST in default.nix's installPhase, right after the tree is
copied into `$out/share/omarchy` and before any of this file's own
substituteInPlace edits -- so every one of those edits keeps matching the
backported text rather than the text it replaces. One of them has to,
because the patch removes what it would otherwise match:

**The retargeted 4096 cap.** The #1153 patch replaces the background
plugin's base (still) layer, an `Image` sourced from `displayedBackground`,
with a `BackgroundMedia` that draws stills itself and stays empty behind a
video so OWE's own compositor layer shows through. The 4096-wide
`sourceSize` cap just above it in default.nix -- there so a wallpaper over
`GL_MAX_TEXTURE_SIZE` does not render a silent black screen, see that
comment -- loops over `displayedBackground oldBackground
incomingBackground`, and the first of those no longer has a matching
`Image` to patch. So the loop drops `displayedBackground` and keeps only
the transition layers it still applies to, and a second, separate
`substituteInPlace` retargets `BackgroundMedia.qml`'s own cap instead.
Upstream's text is `root.version > 0 ? width : 0` -- it only caps
`sourceSize` once a cache-busting `version` is in play, and otherwise
leaves it at 0, which Qt reads as "decode at full size". The substitution
changes the `0` to `4096`, so the common, unversioned case gets the same
cap the loop above gives the transition layers.

**Carried as-is:** #6792's battery service polls `powerprofilesctl get`
every two seconds, forever, so the lock screen can drop its video feed in
power-saver mode (`powerSaverActive` in `LockView.qml`). That is upstream's
interval and cost, not owe's: owe's own battery policy is in
`~/.config/owe/config.toml`.

**ffmpegthumbnailer.** `omarchy-menu-images`'s video branch and the lock
screen's `poster.sh` both call it. It is already in `runtimeDeps`, put there
for Nautilus's thumbnails. Removing it from that list now breaks video
thumbnails and the lock-screen still.

**Deleted by the quattro bump.** When nixarchy moves its base release off
v4.0.4, the target release carries both PRs' work natively and this patch
stops applying -- which is the point. Delete the patch file, the `patch
-d` line and its comment, and the retargeted-4096-cap comment and
substitutions, together. The package (pkgs/apps/owe.nix) and the
`programs.nixarchy.owe` module stay: nothing about them is specific to
this one release's shell.

## omarchy-shell finds its instance by config path, which moves here

#963: omarchy-shell finds the running instance by CONFIG
PATH. On Arch that is /usr/share/omarchy -- one stable
path, so the match is correct and cheap. Here it is a
store path that changes on every rebuild, so after a
redeploy the caller holds the new one, the running shell
registered under the old one, and every IPC call misses:
a plugin keybind that silently does nothing.

Not sent upstream, because there is no bug upstream. This
is a consequence of the port making the path unstable.

Path FIRST: a machine that has not rebuilt since login
never reaches the fallback, so the ordinary case cannot
regress. The fallback asks qs which instances exist and
selects by id, which survives the path moving.

Measured before it was written: a stable symlink in front
of OMARCHY_PATH does NOT work -- qs matches the path as
given, not canonicalised, so the symlink is simply a
different string and finds nothing.
Why: pkgs/AGENTS.md#the-tree-a-restarted-shell-runs-982
Why: pkgs/AGENTS.md#display-text-size-on-a-managed-config-948

The guard is a FILE, not an inline block: this phase was
1,910 bytes from MAX_ARG_STRLEN when #948 first tried it
inline, and the build failed with "Argument list too
long" naming nothing (#997). A path costs ~60 bytes.

<a id="the-menu-asks-pacman-and-ignores-disabled-1301"></a>
## The menu asks pacman, and ignores disabled (#1301)

Omarchy's menu (`shell/plugins/menu/MenuModel.js`, `guardHelpers()`) defines
bash *functions* `omarchy-pkg-present` and `omarchy-pkg-missing` before it
evaluates any guard, built from `pacman -Qq` / `pacman -Qi`. A function
shadows a PATH command of the same name, so nixarchy's own
`nix-bin/omarchy-pkg-present` was never reached and every guard concluded
"not installed". Stable v4.0.4 also drops `disabled` in `normalizeItem`, so
the rows nixarchy marks `disabled` never dimmed.

The fix is in the shell, not a fork: `default.nix` rewrites the two lines
that define `__omarchy_pkg_has` (`1301-pkg-has.{old,new}.js`) to apply the
PATH rule, because the batch avoids forks. `checks.menu-guards` asserts the
in-shell copy agrees with `bin/omarchy-pkg-present`, so the two cannot drift.

The `disabled` half needs nothing from us any more. It was carried as
`1301-menu-disabled.patch` (omacom/omarchy#6955) until stable moved to
Omarchy 4.5 (#1405), whose `MenuModel.js` and `Menu.qml` keep, evaluate and
dim `disabled:` rows themselves; the patch was deleted with that bump.

The pacman snapshot lines above the rewritten ones are left dead on purpose:
edge builds them in `guardPackageSnapshot()`, so their text differs between
pins, while the two replaced lines read the same on both.

<a id="nixarchy-menu-loads-synchronously-1313"></a>
## nixarchy-menu loads synchronously (#1313)

Enabling nixarchy-menu could segfault Quickshell (#1313). The backtrace is
`QQmlConnections::setTarget` <- `connectSignalsToMethods`, reached from a
binding write inside `QsIncubationController::incubate`: a `Connections` was
retargeted while its component was still incubating, which Qt 6.11 does not
survive. The `Connections` is nixarchy-menu's `providers/Applications.qml:32`
(`target: root.library`).

Two routes into the retarget were seen: `core/ApplicationLibrary.qml`'s
fallback Loader creating Omarchy's `AppLibrary.qml` mid-incubation, and the
scoped shell API arriving mid-incubation. Plugin-registry timing decides
whether `library` changes inside the window, and the stock menu's unload in
the same pass shifts it, which is why unrelated PRs flipped it.

Fixing only route 1 (fix (a)) crashed in 1 of 3 runs (unpatched: 3 of 3 SEGV).
So `default.nix` rewrites the shell's `panelLoader`, keeping whatever `active`
expression upstream ships (39d35ba added `!shell.startupDeferring`),
to `asynchronous: panelEntry.pluginId !== "nixarchy.menu"`: the panel is
created in one step and the retarget happens after incubation. The inner
loaders were already synchronous; they only ran nested because the outer
load was not.

Only nixarchy-menu is synchronous, not every plugin: Mode A, the owner's
decision of 2026-10-17. A future `keepLoaded` plugin with the same
`Connections` pattern is unprotected.

Drop it when nixarchy-menu survives an asynchronous load, proven with the
same `checks.session` runs. The defect is nixarchy-menu's own; the follow-up
issue is olafkfreund/nixarchy-menu#28.

<a id="wallpapers-are-capped-at-4096px-so-they-can-become-a-texture"></a>
## Wallpapers are capped at 4096 px so they can become a texture

Moved here from `pkgs/omarchy/default.nix`'s install phase, which has a byte budget (`checks.install-phase-budget`, #948).

Omarchy ships wallpapers up to 7680px wide. Anything wider than
GL_MAX_TEXTURE_SIZE cannot become a texture, and the background renders
black with no error anywhere -- Qt reports the image Ready, the layer
surface exists at full size, and nothing is drawn. 4096 is the limit on
llvmpipe and on plenty of integrated GPUs, and 5 of the 8 backgrounds in
the default theme are over it.

sourceSize caps what Qt decodes to. Setting only the width keeps the
aspect ratio, and 4096 is wider than any display this would be shown on,
so there is no visible loss -- and every machine decodes less. A plain
constant rather than anything derived from Screen: Screen is an attached
property that does not resolve inside an Image, and a QML error here
would take out the whole background rather than just the size hint.

displayedBackground dropped from this loop (#1153): the 1153 patch above
replaces that layer's Image with a BackgroundMedia, which draws through
its own Image with its own sourceSize.width, retargeted just below. The
transition layers (oldBackground, incomingBackground) are untouched by
that patch and still match here.

<a id="every-web-app-failed-with"></a>
## Every web app failed with

*Update, 4.0.5:* the `env -u BROWSER` edit described below was dropped;
upstream's `omarchy-cmd-default-browser` does it now.

Moved here from `pkgs/omarchy/default.nix`'s install phase, which has a byte budget (`checks.install-phase-budget`, #948).

Every web app failed with

  Error: Path "--app=https://messages.google.com/..." does not exist!

omarchy-launch-webapp resolves the browser by reading Exec= out of a
.desktop file and passing the binary to uwsm-app. When that lookup finds
nothing the substitution is empty, so `--app=<url>` lands where the
program should be and uwsm-app reports it as a missing path.

It found nothing because the fallback names chromium.desktop, which is
what Arch installs. NixOS calls it chromium-browser.desktop. The default
browser here was a Chrome web-app profile entry -- chrome-<id>-Default
-- which matches none of the patterns upstream lists, so every launch
took the fallback and every web app was broken: all nine that call this
directly, plus HEY and Zoom through their handlers.

Both names are tried rather than one swapped for the other, because
someone may have a chromium.desktop of their own and upstream's name
should keep working.

<a id="zed-theme-setter-has-no-upstream-equivalent"></a>
## The Zed theme setter has no upstream equivalent (#1398)

And call the Zed setter, which upstream has no equivalent of.

omarchy ships omarchy-theme-set-{vscode,obsidian,claude,foot,
tmux,...} and nothing for Zed: its own installer reaches for
a third-party AUR package (`omarchy-pkg-add zed omazed`)
which cannot work on v4 -- that tool defaults to the v3 theme
path, installs into a `theme-set` hook where v4 runs
`theme-set.d/`, and hardcodes /usr/bin. So nix-bin carries
the setter upstream is missing, and this line is what makes
the theme switch actually reach it.

Appended after obsidian rather than anywhere in the list: the
order is upstream's and the two either side of it are the
other editors, so a future upstream -zed lands in the same
place and --replace-fail catches the collision.

<a id="version-channel-reads-nixos-version"></a>
## omarchy-version-channel reads nixos-version (#1398)

And the line under it said "unknown".

omarchy-version-channel decides between "stable" and "edge" by grepping
/etc/pacman.conf for Omarchy's package mirrors. There is no pacman.conf
here, so both halves fell through to their "unknown" branch and the
splash carried a permanent unknown under the OS line.

The nixpkgs this system was built from is the honest analogue -- it is
the answer to the same question, "which package set am I on" -- and
nixos-version is on PATH for every user. Falling back to exiting 1
rather than printing something: fastfetch drops a command module that
fails, which is better than a line that says nothing.

Spliced in front of the FIRST grep rather than before the final
comparison. Put after them, the pacman lookups still run and still
write "No such file or directory" to stderr on every new terminal --
answering correctly while looking broken.

<a id="default-agent-menu-commands-use-the-id"></a>
## Default-agent rows use their id as their command (#1398)

4.0.3 added four: cursor-agent, hermes, muse, openclaw. The
assertion at the end of this phase is what found them -- it
failed the build of the bump rather than letting four rows
ship that tick for an agent the machine does not have.

All four use their id as their command, checked against
upstream's own bin/omarchy-default-agent: muse says so
outright (`bin=muse` in its package spec) and the other three
set `agent=<id>` with no separate binary. antigravity below is
still the only one that differs, and it is written out for
exactly that reason.

Getting a command name wrong here fails SAFE: the row simply
never ticks, which reads as "that agent is not installed".
The direction that would matter -- ticking for an agent that
is absent -- is the one this loop exists to prevent.

<a id="omarchy-agent-gets-antigravity"></a>
## omarchy-agent gets Antigravity (#1398)

Google deprecated gemini-cli in favour of Antigravity (`agy`), and upstream's
launcher has no case for that name -- which is an "Unsupported default agent"
rather than an agent.

<a id="typed-agents-go-through-a-nix-dispatch-directory"></a>
## Typed agents go through a Nix dispatch directory (#1625)

Upstream routes a typed `claude`, `codex` or `grok` to the selected account
through mise's `[wrappers]` (`etc/mise/conf.d/omarchy-agent-accounts.toml`).
nixarchy ships no mise, so `$out/share/omarchy/agent-dispatch/{claude,codex,grok}`
takes its place, prepended once by `default/bash/init`, `zsh-rc` and `fish-rc`,
and carried on `omarchy-agent`'s launch command because the menu's `bash -c`
sources no rc and a terminal started through uwsm does not inherit its
environment.

- **A directory, not shell functions:** a function does not reach an agent's
  subprocesses when one agent spawns another.
- **Exec, not a function:** each wrapper execs this generation's
  `omarchy-agent-account-exec`, which resolves the real CLI under the stripped
  PATH and puts this generation's dispatch directory back before execing the
  agent, so subprocesses are routed too.
- **Stripped by suffix (`*/agent-dispatch`), not by store path:** after a
  rebuild, a long-lived shell still holds the directory of the generation it
  started in, and an exact store-path match would leave that one on PATH and
  loop forever (`omarchy-agent-real-path`).

<a id="sddm-lastuser-is-seeded-in-main-qml"></a>
## SDDM lastUser is seeded in Main.qml (#1398)

Omarchy's greeter is password-only: it shows no user list and logs in
whoever userModel.lastUser says, which upstream's installer seeds into
/var/lib/sddm/state.conf. Nothing seeds that here, so on a fresh machine
lastUser is "" and SDDM answers every password with

  pam_unix(sddm:auth): check pass; user unknown
  Authentication for user  ""  failed

with no user list to pick from -- an install that cannot be logged into.
SDDM writes state.conf itself after the first successful login, so this
only has to cover the case where it does not exist yet.

NameRole is Qt::UserRole + 1 in SDDM's UserModel. --replace-fail so that
an upstream rewrite of this line fails the build rather than silently
restoring the lockout.

<a id="shell-rc-files-name-their-own-omarchy-path"></a>
## The shell rc files name their own OMARCHY_PATH (#1398)

Make the shell rc files say where they actually are.

All three open with a fallback to /usr/share/omarchy for when
OMARCHY_PATH is unset. On NixOS that path can never exist, so any
context that sources one of these without the variable already
set -- a systemd unit, a container, ssh with a restricted
environment -- gets

  no such file or directory: /usr/share/omarchy/default/bash/envs

and none of the aliases or functions. It works today only because
environment.sessionVariables puts OMARCHY_PATH in
/etc/set-environment and the login path reads that first, which
is a lot of machinery for a file that already knows where it
lives: it is installed here, at a path this build knows.

So the fallback becomes that path. Nothing else changes -- an
OMARCHY_PATH that is already set still wins, which is what makes
`omarchy dev link` work.

## The boot splash wears the nixarchy wordmark

Plymouth draws the screen you type a LUKS passphrase into, so leaving it upstream's means the first
thing a person sees on their own machine, before they have logged in once, is another project's name.
The build renders the nixarchy wordmark over the theme's `logo.png`.

It is overwritten in place rather than shipped as a second theme, as the greeter is:
`boot.plymouth.theme` and `themePackages` have to move together or NixOS asserts on a theme that is not
in the package list, and one asset swap avoids that. `logos/oma.png` is left alone on purpose:
`omarchy.script` does not draw it, and replacing files nothing reads is how a build starts carrying
artwork no one can account for.

The theme's `Name=` and `Description=` are renamed too. They are not drawn at boot (the script renders
`logo.png` and whatever message plymouth passes it), but `plymouth-set-default-theme --list` and
`omarchy-plymouth-current` report them, and a machine describing its own splash as another project's
is wrong in the one place someone would go to check. The directory stays `omarchy`: renaming it means
moving `boot.plymouth.theme` and `themePackages` together, the trap the bootSplash option's own comment
documents. (Moved here from the install phase, which has a byte budget, #1985.)

<a id="boot-splash-animation-is-played-at-build-time"></a>
## The boot splash animation is played at build time (#1398)

And the animation. The wordmark arrives by way of ttfx, the same
text-effects engine the screensaver runs, over the same ASCII banner
-- so what a machine shows while it boots and what it shows while it
idles are the same mark drawn by the same tool.

ttfx cannot run at boot: it writes to a terminal and Plymouth is not
one. So the effect is played here and kept as stills.
--parity-dump is ttfx's own parity-harness output -- whole frames on
a virtual clock rather than cursor moves paced against the wall --
which is what makes this reproducible rather than a recording of how
busy the builder was. It is an undocumented flag, hence the frame
count asserted below: a ttfx bump that changes the effect, or drops
the flag, fails the build instead of quietly shipping something else.

<a id="shell-panel-open-verbs-are-carried"></a>
## The shell panel-open verbs are carried (#1398)

The shell can open a panel and cannot say whether one is
open, so anything driving the desktop -- a script, or an
agent -- finds out by taking a screenshot, which is
expensive enough that callers skip it and proceed on
assumption. That is how a mis-aimed keystroke queued a
package removal into apps.nix with nothing surfacing it
(#749). shell.qml already knows: isPluginOpen() is what
toggle() consults. The fragment only exposes it.

CARRIED, and meant to be dropped. AGENTS.md section 11 is
right that a fix to how Omarchy behaves belongs upstream,
and this is re-applied at every source bump until it
lands there. Delete it the moment upstream has the verbs.

The anchor is asserted before the insert: awk inserting
nothing would leave a shell that still works and silently
lacks the verbs, which is the shape AGENTS.md section 4
warns about.

## The package ledger is the decision record (#1572)

`omarchy-package-delta.sh` reports that an install list changed. It records no
decision, so when Omarchy 4.5 added Hype, Monologue, Signed, Disktree and the
titlebars plugin, five new names went unpackaged from rc1 to rc3 with every
check green. `data/omarchy-packages.nix` is the record: every name in
`install/*.packages` has a row (`nix`, `module` or `skip` with a reason), and
`checks.omarchy-package-ledger` fails on a name with no row, a row with no
name, and a `nix` attribute that does not evaluate. A bump that adds a package
now fails until somebody decides about it.

Disk Usage is one of those decisions. Upstream replaced `dua i /` with
Disktree (`migrations/1791345484.sh`), so `dua` left `runtimeDeps` and
`disktree` took its place.

## omarchy-apply-lock resets PATH to nothing

Moved here from `pkgs/omarchy/default.nix`'s install phase, which has a byte budget (`checks.install-phase-budget`, #1623).

omarchy-apply-lock resets PATH when it runs as root, and the value it resets to is empty on NixOS.

Upstream's reasoning is sound and worth keeping: an install or upgrade may start this helper as root, and it does not want optional commands resolving out of a user-writable directory. On Arch the answer is /usr/bin and friends. Here those hold nothing, so the script would lose `tee`, `getent` and everything else it shells out to. It writes PAM files for the lock screen, so the failure would be a lock screen that cannot authenticate, discovered at the worst moment.

The patch uses /run/wrappers/bin first, then the system profile: the same two directories a root login gets here, both root-owned, which is exactly the property upstream is reaching for.

New in 4.0.3, and `checks.session` caught it. That check scans every shipped command for /usr and is the reason this is a patch rather than a surprise on somebody's laptop.

## Check command paths before queueing Edge

Quattro added a secondary command-discovery directory and a packaged directory
for identifying retired helpers. Both had Arch defaults. Use the NixOS system
profile for discovery and the packaged command tree for the inode comparison.
Keep the explicit overrides so checkout testing can control both directories.

Before dispatching a changed Omarchy pin, apply the scan in `tests/session.nix`
to the packaged `share/omarchy/bin` files. Compare its results with that test's
named exceptions. This catches a new runtime path before the session VM runs
and distinguishes an active lookup from an inert path that warrants an exception.

<a id="osaka-jade-is-bundled-again-1698"></a>

## Osaka Jade is bundled again (#1698)

Upstream dropped Osaka Jade in a1ea6096d, leaving a staged copy usable but no
source for refresh or re-selection (#1698). The package pins
`omacom/omarchy-osaka-jade-theme` and adds it to the packaged themes tree.
Treat it as an installed theme: `bin/omarchy-theme-set:25-35,290-294` excludes
all `*.lua`, `alacritty.toml`, `foot.ini`, `ghostty.conf`, `kitty.conf`,
`vscode.json`, and symlinks. Refresh the pin by hand because the nightly reviews
`flake.lock`, not `fetchFromGitHub` revisions; inspect and refilter the new tree.
If upstream bundles it again, the collision refusal signals dropping this carry.

## User-file migrations (#1610)

Omarchy's migrations are not run here (`omarchy-migrate` is a refusal), so a
change a release makes to a file the seed copied once never reaches a machine
installed before it. v4.5 moved the bar to `centerBegin`/`center`/`centerEnd`
and stopped reading `bar.centerAnchor`, so a v4.0.x seed lost its centred
clock and never got Elsewhen.

`omarchy-migrate-user` ports three legacy bar migrations (`1790042972` Elsewhen
after the clock, `1791968925` tray order, `1791969355` centre split), in that
order, from the `post-boot.d/user-migrations` hook. The legacy pass runs only when
`.bar` still has `centerAnchor` (only v4.0.x seeds do), and the key stays in
the file because nothing in 4.5 reads it.

- **IPC only.** The running shell owns `shell.json` and rewrites it from
  memory, so a direct write is lost or clobbers the user's change (#847; the
  `build.yml` step "Nothing we ship writes shell.json" enforces it). Every
  legacy change is `putBarWidget` or `moveBarWidget`. The local-models ports
  (`1795200237`, `1795380483`) use `migrateLocalModelsBar` in the normal
  migration list, so a fresh seed receives their markers along with the other
  listed migrations. The shell evaluates their guards against its live
  layout and writes via `mutateShellConfig`; the local-models service keeps
  its own enablement state. If a listed bar migration remains pending, later
  bar entries wait for the next login while unrelated migrations keep running.
- **A refused move is a reply, not an exit status.** `moveBarWidget` prints
  e.g. `widget at center[0] is not omarchy.clock` and leaves the file alone.
  A reply other than `ok` leaves the migration pending. The script also checks
  the file after `ok` to confirm the shell saved the change.
- **Markers** are upstream's own: `$OMARCHY_MIGRATION_STATE/<id>.sh`, default
  `~/.local/state/omarchy/migrations`, written only once the file shows the
  result. A shell that never answers means no marker, and the next login retries.
- **Partial:** duplicate trays stay (IPC has no delete, and no nixarchy seed
  had two), so `1791968925` is `partial` in the ledger.

Every migration that touches a user's files has a decision in
`data/user-migrations.nix`: the triage lists a migration whose text matches
`HOME|XDG_CONFIG|\.config|shell\.json|~/`, or that names an `omarchy-*` command
whose row in `data/user-migration-commands.nix` has `follow = true` (one level
of calls; #1763). **A bump that brings new migrations or commands:** run
`checks.user-migrations-ledger` and add a row for each id or command it names;
a command row says whether the command writes a user's own files (`follow`),
and its `edge` marker says on which pin the row is needed. It still cannot see
writes through a sourced helper, through `$OMARCHY_PATH` scripts that are not
`omarchy-*` commands, through tools such as `xdg-settings`, `xdg-mime`,
`gsettings`, or `systemctl --user` without naming a home path, and calls more
than one level deep.
`checks.user-migrations` compares the port with upstream's own scripts run on
the same fixtures, through a stub of the shell's IPC; `checks.plugin` runs it
against the real shell.

1787481315 is the second port, re-staging a repository-installed theme once
(#1705). It uses nixarchy's own script because activation repairs vanished
themes, and its refresh must reach only repository-installed themes.

## Notification history keeps text for the newest rows (#1663)

904-notification-history-text.patch: only the newest
notifications keep their text in the shell's history;
older rows keep who and when, and day-old cards don't
come back (Nixi #220). It sits on 902/903, which patch
the same file. checks.notification-store and
checks.session prove it.

CARRIED until omacom/omarchy takes it. --fuzz=0, so a
source bump that rewords the hunk fails at build time
instead of applying somewhere else.

The comment lives here, not in installPhase, because
installPhase is measured by checks.install-phase-budget
(#997): this text tipped the edge build over it.

## The watcher reaper checks the scan (#1923)

1923-reaper-check.patch (CARRIED): the watcher reaper's
exit re-ran every plugin sync; it now only checks the
scan. It is the last of the shell.qml and
PluginRegistry.qml edits in default.nix, because its
context is their result.

1923-rescan-guard.patch applies only where shell.qml has
the shell-level rescanPlugins() (quattro); v4.5.0 has
none, so a grep decides. Both drop together.

## refresh_shell_config has no rescanPlugins fallback (#901)

After every external shell.json write (omarchy bar, Bar
Folder layout.sh), refresh_shell_config sends
reloadConfig. If the shell missed the 2 s IPC timeout,
which a shell still rebuilding its bar from the previous
save does, it fell back to rescanPlugins: a reload of
every plugin. The shell applies the write through its own
file watch anyway (proven under QS_DISABLE_FILE_WATCHER=1),
so the fallback only ever added a full reload. CARRIED, and
meant to be dropped with the rest of #901 once upstream
fixes it. The whole function is the needle, so a reworded
one fails the build. It is built with printf, not a
multi-line literal: see "A long build phase is one indented
string, and it strips one indent" above.

<a id="the-greeter-follows-the-omarchy-theme-1927"></a>
## The greeter follows the Omarchy theme (#1927)

The SDDM theme is copied and altered during `installPhase`. Patch that built
tree in `postInstall`, so the hunk includes nixarchy's `currentUser` fallback
and the generated logo, and the measured `installPhase` stays below its byte
budget. `--fuzz=0` makes an upstream theme change fail the build instead of
silently placing a hunk in the wrong spot.

The optional user theme is published as `theme.conf.user` at runtime. The QML
validates colours and a generation-local wallpaper path before using them;
missing values fall back to the built colours. `Tinted.qml` contains the effects
import so an unavailable effect leaves the plain PNGs usable.

<a id="fcitx5-packaged-png-glyphs-1688"></a>

## Fcitx5 packaged PNG glyphs (#1688)

CARRIED, not meant upstream: Arch's fcitx5 ships SVG glyphs, while NixOS
26.05 ships PNGs. `1688-fcitx5-png-glyphs.patch` links both formats and
rewrites `Image=*.svg` to `.png` in the copied theme only when the packaged
SVG is absent and the PNG exists. It applies after the NixOS path substitution
with `--fuzz=0`, so a changed upstream script stops the package build.
The post-boot hook repairs an existing generated theme once at the next login.
`checks.input-methods` covers the packaged glyphs; `checks.session` covers
the generated theme and the repair.

## Power actions authorise before closing windows (#1659)

CARRIED: `1659-system-authorise-first.patch` schedules reboot and power-off
before closing windows, so a refused polkit request leaves the session intact
(nixos_config#2761). It also reports a timed-out authorisation dialog.
`checks.session` probes denial, timeout and success for both verbs.
Drop the patch when omacom/omarchy authorises before closing windows and
reports a timed-out dialog; `--fuzz=0` will catch changed upstream context.

<a id="speaker-tuning-execstart"></a>
## Speaker tuning's unit names `/run/current-system/sw`

Every unit in default/systemd/user has ExecStart=/usr/bin/..., and one
of them is not a dead file: `omarchy-audio-tuning` installs
omarchy-speaker-tuning.service from there into ~/.config/systemd/user
every time the tuning is switched on, so that /usr path travels out of
the store and into a real unit. systemd requires an absolute ExecStart,
so there is nothing to fall back to on PATH -- the service would fail to
start with status=203/EXEC and the tuning would never appear.

/run/current-system/sw rather than pipewire's store path, for the same
reason install/user/xcompose.sh points at /etc: what this writes into
$HOME outlives the generation that wrote it, and a store path would go
stale the first time that generation was collected, taking the
already-installed tuning down with it. pipewire is deliberately not a
dependency of this package either -- it is the audio daemon the running
system provides, and services.pipewire.enable is what puts it there.

<a id="onepassword-extension-dir"></a>
## 1Password's Chromium extension is a NixOS option

1Password's Chromium extension, installed the way NixOS installs one.

Upstream drops a JSON stub into /usr/share/chromium/extensions with sudo,
which Chromium reads on startup. That directory is in the store here and
the write simply fails. NixOS has the same feature as an option, so the
answer is to name it rather than to find somewhere writable to imitate it.

echo lines rather than the heredoc this was first written as. A heredoc
terminator has to sit at column 0 of the generated script, and this text
is indented twice over -- once as an indented Nix string and once as the
body of a shell function -- so bash never found EXTMSG and the whole
script stopped parsing:

  syntax error: unexpected end of file

substituteInPlace cannot see that and neither can the build: the
installer was a syntax error for as long as this patch existed. `bash -n`
over the patched bins is what catches this class, and nothing else does.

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

<a id="chrome-s-policy-on-edge-1764"></a>
## Chrome's policy on edge (#1764)

On edge (`quattro-user-files.sh`, `passthru.chromeExtensionsPolicy`), the
package rewrites `file:///usr/share/omarchy/` to `file://$out/share/omarchy/`
in `default/chromium/policies/chrome-extensions.json` and
`default/chromium/crx/updates.xml`, and `modules/nixos.nix` installs
`opt/chrome/policies/managed/{omarchy,omarchy-extensions}.json` from the
package.

Each of our policy files — Chromium's `omarchy.json` included — is filtered
with `jq` to drop every policy name the user sets in
`programs.chromium.extraOpts`, because Chrome and Chromium treat a policy set
to different values across two managed policy files as undefined.
The filter applies only when `programs.chromium.enable` is true; a user's own
`ExtensionSettings` in `extraOpts` replaces ours wholesale, removing Omarchy's
three extensions, because two managed files cannot both set a dictionary policy.

**Not shipped, and why:**

- `chrome-flags.conf`: nixpkgs' `google-chrome` wrapper never reads it, adds
  its own Ozone flags, and Chrome ignores `--load-extension`.
- Migration `1794391847` (1Password): nixarchy's 1Password installer names
  `programs.chromium.extensions` instead.
- `omarchy-dev-pack-chrome-extensions`: a maintainer tool for packing the CRXs
  upstream.

**`update_url` serves the first install only.** Upstream ships
`chrome-extensions.json` without `override_update_url`, so once Chrome installs
a bundled CRX from the store, a newer CRX in a later release does not reach
that installed copy. That is an upstream candidate and is not patched here.

Chrome itself is unfree, so no check builds or runs it; `checks.chrome-policy`
and `checks.coexistence` verify the packaged files, CRXs and `/etc` entries.

## nix-update is patched for the updaters only (#1851)

`nix-update-archive.patch` makes `get_flake_store_path` run `nix flake archive`
before `nix flake metadata`, because nix 2.35 reports a dirty tree's store path
without writing it. REPORTED upstream as Mic92/nix-update#693; a carried patch
until that lands, then delete it and the `newScope` in `nixarchy-apps`. Only
`nixarchy-apps` is built with it: `final.nix-update` is untouched. Why:
`docs/internals/flake.md#nix-run-update-rewrites-the-pinned-versions-and-ha`.

<a id="quattro-script-ports"></a>
## Script patches that span three pins (#1896)

`pkgs/omarchy/quattro-script-ports.sh` patches the fingerprint setup, first-run
`wifi.sh` and the local model runner. It is sourced, not inlined, because the
install phase sits at its size budget (`checks.install-phase-budget`).

Each patch must hold under three pins at once: `main`'s tag, the current
quattro, and an older quattro that edge falls back to when a candidate is
refused. So a patch picks its branch by the text it finds, and every branch
uses `--replace-fail`. The one exception is `wifi.sh`, whose update probe
quattro removed: with no probe there is nothing to patch, and any other
`checkupdates` line fails the build. The runner loop takes whichever of
`omarchy-models` (quattro ebd2974+) and `omarchy-agent-local` (older edge)
is shipped; the tag ships neither.

A guard of the form `[ -e old-name ] && patch` is what let the rename through
silently: at ebd2974 the old file was gone, the patch skipped, and only the
bin ledger noticed `omarchy-models` still calling pacman.

`omarchy-system-sddm-recover` (#1905) names `sddm.service`, which NixOS does
not have: SDDM runs as `display-manager.service`, so the script would exit 0 on
every resume. The patch renames both calls. The tag and edge before ebd2974 ship
neither the script nor its sleep drop-ins; drop-ins without the script fail the
build, since that is a rename the hook in `modules/nixos.nix` would miss.

## The keybindings menu drops undescribed submap binds

`omarchy-menu-keybindings` lists every bind Hyprland reports. A hint plugin
registers about 2,800 undescribed binds in non-default submaps, and the list
then exceeds the 128 KiB single-argument limit that `omarchy-menu-select`
hands to perl and omarchy-shell, so the menu never opens. The package drops a
bind that is in a non-default submap and has no description.

Because the output changes, the script's cache tag is rewritten to
`v<N>-submaps`, so a cache written by the unpatched script is not reused. The
tag moves with upstream (v19 on the tag pin, v22 on quattro 9b695d7). The
build fails with "cache tag moved" when no listed version matched, so a new
tag has to be added to the loop rather than silently missed.

<a id="theme-set-copies-from-the-store-writable"></a>
## omarchy-theme-set copies from the store writable

`$OMARCHY_THEMES_PATH` is a store path, and `cp -r` preserves its modes,
including `r-xr-xr-x` on directories. Upstream copies the chosen theme into
`~/.local/state/omarchy/current/theme`, so on NixOS that staging directory
landed read-only and the next theme switch could not clean it up:

    rm: cannot remove '.../current/theme/backgrounds/0-winding-road.jpg':
    Permission denied

On Arch the source lives in `/usr/share` with writable modes, so upstream
never has to think about it. Both of `omarchy-theme-set`'s copies from the
store (the theme, and the packaged stills below) carry `--no-preserve=mode`.
This text was a comment in the install phase until the edge pin pushed that
phase over its budget (`checks.install-phase-budget`).

<a id="the-stock-themes-stills-are-their-own-package"></a>
## The stock themes' stills are their own package

Omarchy 4.6 moved the built-in themes' stills out of its tree into
`omacom/omarchy-themes-backgrounds`. Arch installs them with the
`omarchy-themes-backgrounds` package, a hard `depends` of `omarchy` in
`omacom/omarchy-pkgs` and in no `install/*.packages` list. `omarchy-theme-set`
copies them in from `OMARCHY_PACKAGED_THEMES_PATH`, which defaults to
`/usr/share/omarchy/themes`. Nothing is there on NixOS, so every stock theme
fell back to `omarchy-theme-bg-generate`'s `omarchy.png`: the mark in the
theme's accent on its background colour (#2246).

`pkgs/omarchy-themes-backgrounds` installs them as the PKGBUILD does, and the
`omarchy` package bakes its path into the default of both readers
(`omarchy-theme-set`, and `omarchy-theme-bg-boot-intro` through
`quattro-boot-refuse.sh`), through the `packagedThemes` attribute.

- **A substituted default, not a session variable.** `omarchy-theme-set` runs
  from Home Manager's first-run seeding with its own `env`, from migrations,
  keybindings and the menu. A default in the script reaches all of them, and
  `OMARCHY_PACKAGED_BIN_DIR` is already handled that way in `default.nix`. Setting
  the variable still overrides it, as upstream's own `test/cli` does.
- **`--no-preserve=mode` on the packaged copy too.** The copy is
  `cp -r --update=none`, and from the store it stages every still `0444`.
  A flat directory still lets the next switch's `rm -rf` through, but a user
  theme's overlay of the same name fails to replace one (silently: its
  `cp` runs with `2>/dev/null`), and the intros and loops
  (`backgrounds/intros/`, `backgrounds/loops/`) would arrive as `0555`
  directories that wedge the next switch, as the theme copy above them once did.
- **Refresh the pin by hand**, like Osaka Jade's: the nightly reviews
  `flake.lock`, not `fetchFromGitHub` tags. Upstream tags by date
  (`vYYYY.MM.DD`), and the `omarchy` PKGBUILD names the minimum it needs
  (`>=2026.11.25` for 4.6.1).
- **Not packaged:** `omarchy-themes-intros` and `omarchy-themes-loops`
  (#1847). A theme switch copies them only when their directory exists.

`checks.theme-backgrounds` runs the shipped `omarchy-theme-set` headless
through two switches, and the session check's `/usr` scan no longer lists
`omarchy-theme-set` as an exception.
