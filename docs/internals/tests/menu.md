# tests: The menu and its rows

Moved verbatim from `tests/AGENTS.md` (#2302), which indexes these sections.

## menu-verbs reads a literal line, and the spelling it cannot parse is green

`tests/menu-verbs.nix` extracts a CLI's verbs by sed-ing for

    case "${1:-}" in

and nothing else. A command with a default verb naturally wants

    case "${1:-serve}" in

which is a better spelling of the dispatch and yields an **empty verb list**.
That is not a failure: `scan` reports a row whose verb is missing from the
list, so with no list every row naming that CLI passes. The check would go on
being green while covering nothing -- for that CLI and only that CLI, which
is the part that makes it hard to notice.

The floor is the only thing between that and a silent pass:

    test "$(wc -l < remote-verbs)" -ge 3

and the file already says why (*"An empty verb list makes every row below
pass, turning 'the dispatch stopped parsing' into a green check"*). It works,
but it only fires for a CLI somebody remembered to give a floor, and nothing
makes you.

So when you wire a new command in:

1. spell the dispatch `case "${1:-}" in` and handle `""` as the default verb,
   with a comment at the line saying why, or the next person will tidy it back
2. add the floor in the same edit as the `scan`
3. read the printed `<cli> accepts: ...` line and check your verbs are on it.
   A pass proves nothing until that line is non-empty and right

Found writing `nixarchy-remote` (#1015, removed in #1462), which was spelled
`"${1:-serve}"` first. `nixarchy-secret` is the live example.

## Menu aliases: the words are a judgement, and only where they lead is checked

`checks.options` asserts that the Nixi row carries its `when` guard and that no
second nixi row exists, and `checks.menu-verbs` asserts the actions are
commands the CLI accepts. Neither says anything about the **nine Ask rows'
aliases** added in #961, and no check here can.

Since #1302, `tests/menu-tree.py` (run by `checks.menu-verbs`) checks that every
alias two rows share, or that an exact id shadows, summons the winner pinned in
its `EXPECTED` table. It still says nothing about whether the words are the
right words, which is the judgement the rest of this section describes.

Two reasons, both worth knowing before someone writes a check that looks like
coverage:

- **The matching is not ours.** The palette that searches these rows is
  nixarchy-menu, in another repository. Nothing in this tree exercises it, so
  "typing `system slow` finds *Make it faster*" is unverifiable from here.
- **The aliases are a guess about wording.** Whether a user types "lag" rather
  than "slow" is a judgement about people, not a property of the file. A check
  that asserts the alias list equals a literal would pass forever and prove
  only that somebody wrote it down twice.

So the aliases are checked by a human typing into the palette. What IS worth
guarding mechanically, and is: that adding them did not disturb the assertion
in `pkgs/omarchy/default.nix`, which requires at least ten `trigger.ask*` rows
and a floating-terminal action on each. The aliases key goes in before
`action`, so that value is untouched.

## menu-close runs the real omarchy-menu against a stub omarchy-shell

`checks.menu-close` (#1070) runs upstream's unwrapped `omarchy-menu` unchanged;
a PATH stub stands in for `omarchy-shell`. It pins two things: the
call-before-hide order (`shell call omarchy.menu dismiss` is always tried
first) and the reply match (a reply of exactly `ok` short-circuits before
`shell hide` runs at all; anything else, or no answer, falls back to hide).
It does not pin an `ok` reply that arrives with a non-zero exit, since
`omarchy-shell` never produces one. What it does NOT
pin is `qs`'s real reply format -- only `checks.session`'s #1069 probe, against
a live shell, sees that.

## menu-keys runs the real Menu.qml headless, and never the shipped menu

`checks.menu-keys` (#1305) loads the built `Menu.qml` into a headless
Quickshell, sends keys with QtTest's `TestCase.keyClick` (real key events, so
the real handler runs) and reads state over IPC.

- Offscreen Quickshell has "No PanelWindow backend loaded", so the harness
  swaps the layer window for a `FloatingWindow` in its own copy of `Menu.qml`.
  `replace_once` dies unless the anchor is found exactly once: a silent
  no-match would test the shipped window, not this one.
- A stub `omarchy-shell` forwards `shell summon omarchy.menu` to the probe, so
  the built `omarchy-menu-select` and `-input` run as the callers.
- 1f (Enter runs a row) is the positive control. Without it an all-quiet 1a
  proves nothing: no key might have arrived.
- **The trap:** on 2026-10-17 one Right keypress against the SHIPPED menu ran
  `omarchy-launch-screensaver force` on p620. It reached nothing only because
  the environment had no compositor variables. A harness that sends keys loads
  a fixture menu whose actions touch markers, never the shipped one, and runs
  with `HOME` and `OMARCHY_PATH` pointing into its own directory.
- `bash -lc` actions take `PATH` from the login profile outside the sandbox,
  so a stub on `PATH` can be skipped there.

`checks.menu-model-merge` is the cheap sibling: node over the built
`MenuModel.js`, for the partial-override merge.
`checks.menu-provider-translations` runs nixarchy-menu's own `translation_check.py`
against the built provider and this flake's Omarchy: the language file
switched live between English and German, and English search words (#2270).
`checks.nixi-search-translations` runs nixi's own `menu_translation_check.py`
the same way against the nixi package and the VM's `programs.nixarchy.tree`
(#2282); it searches each required row by its label, because a user row
holding only a label would erase that row's action.

## menu-tree: reachable by browsing, and what it cannot see (#1302)

`tests/menu-tree.py` applies `MenuModel.js`'s rules to the generated menu
defaults. It walks the screens a user can open from `root` and fails every row
that is not listed on one, naming the cause: an `orphan` (the parent is not a
row), a row `under an action`, or `unreachable` (a cycle, a link). It also pins
every alias that two rows declare, or that an exact id shadows, to the row
`omarchy menu summon` must open. It runs inside `checks.menu-verbs`, so it
shares that check's evaluation of the reference configuration and runs on edge
(`omarchy-edge.yml:239`) with no workflow of its own.

It tests itself first. Before the real run, `menu-verbs.nix` feeds it three
mutated copies of the real menu (the Flatpak parent deleted, a restore row's
`parent` deleted, `backup` added back to an Ask row) and requires each to fail
with its message. A rule that stops firing then fails every build, instead of
reading as a menu that is fine.

The parent rule must honour an explicit `parent`. #1302's own resolver ignored
it and reported the two correct restore rows as unreachable, which was a false
positive in the issue and would have been one in the check.

Three holes, none of them closable here:

A single-owner alias pointing at the wrong row is not mechanically decidable.
`rollback` on `trigger.ask.update` was that shape: one owner, wrong
destination. `backup` is both a deliberate alias of `system.recovery` and the
last segment of `system.recovery.backup`, so no segment rule can tell intended
from accidental. Choosing a new alias means reading `resolveRoute` order by
hand.

`resolveRoute` ignores `when`, so a hidden row can still win a summon. That is
upstream code (#1305).

The user's `~/.config/omarchy/extensions/omarchy-menu.jsonc` and any
`extraEntries` are never checked. The reference configuration has none.

<a id="menu-conditions-and-hibernate-resume"></a>
## menu-conditions and hibernate-resume (#1303)

Five menu rows asked Arch instead of the NixOS machine (Hibernate, Helix, Zen,
the snapshot rows, and the font list's `cursor.pcf`).

- **`menu-conditions`** varies each row's input with PATH stubs and reads the
  generated menu, as `menu-verbs` does. The stubs are sound only because
  upstream's scripts are unwrapped (see "A PATH stub loses to runtimeInputs"):
  check none gained a wrapper before trusting a green.
- **`hibernate-resume`** is a one-node VM. It proves logind's `CanHibernate`
  says `yes` with `boot.resumeDevice` set and disk swap on, and `na` with zram
  alone. Measured before any code was written (scratch `runNixOSTest`, two
  nodes, `zramSwap.enable` on both, a 2 GiB `/dev/vdb` as swap):

  ```
  resume    resume= 253:16  with disk swap: s "yes"  zram only: s "na"
  noresume  resume= 0:0     with disk swap: s "na"   zram only: s "na"
  ```

  So without `boot.resumeDevice` logind answers `na` even with disk swap. It
  needs KVM, so it is claimed in `generated-checks.sh` and runs in the `box`
  job, not the `omarchy` job.

Holes, named rather than closed:

- The swap-file `resume_offset` recipe in the manual is checked as text only
  (`swap-guard`); no VM resumes from a file.
- systemd's EFI `HibernateLocation` path is not booted by any VM.
- Zen is supported for the shipped beta package only: another variant of the
  package hides the row by design.
- Nothing rebuilds a machine to install a missing default browser or editor and
  read `xdg-settings` back; the chain is proved in parts (#1623).
- The default browser's tick reads the desktop id first by table, then by the
  program its first `Exec=` line runs (#2263). A `flatpak run` or `env …`
  launcher names no browser program, so it is not matched and ticks nothing.
  The reverse-DNS ids are checked against the text of nixpkgs' package files,
  not against a built package: no CI layer builds the unfree browsers.

## menu-actions proves classification, not safety (#1304)

`checks.menu-actions` takes every visible row of the generated menu, scans its
action, and follows each `omarchy-*` command it names through the shipped bin
directory, transitively. A hit is a `check-bin-ledger.py` pattern, pacman or
yay, `omarchy-pkg-drop`, or an `rm` into the home directory. Each row that
reaches one needs a reason in `data/menu-actions.nix`; an entry whose row
reaches nothing is stale. That proves every hazardous row was *classified*.

It cannot see `nixarchy-*` commands (modules generate them; they are not in
the tree) or an `rm "$VAR"`. A script patched in place to explain and exit
still reaches its old writers, so it stays flagged and carries a `guidance:`
reason. The walker follows every `omarchy-*` name in a script, whichever
`case` branch it sits in and even inside `echo` text, so a dispatch script
flags every row that calls it, and the reason names the branch. It does not
follow `"$OMARCHY_PATH/bin/omarchy-x"`. Whether a deleting row deletes the
right things is the job of a `runCommand` with a fixture `$HOME`, as `checks.remove-preinstalls` does for
Remove and Restore preinstalls.

Edge entries live only on `edge-candidate`, because the stale rule fires for a
row the channel does not have (#1325).

A row with `disabled = "true"` must have `action = "true"`, and the check
asserts it (#1320). Neither `when = "false"` nor `disabled` stops
`omarchy menu summon <id>`: `openRoute` runs an action row reached by id
or alias before any guard (omacom/omarchy#15742). So a row that must
never run cannot keep a live action.

Three holes no check here closes: that the stock menu actually hides a row with
`when = "false"` (that is MenuModel, and #1301's `checks.menu-guards`), that no
route around the menu, such as `omarchy menu summon <id>`, runs a hidden row's
action (only rows with `disabled = "true"` are asserted to run nothing), and
that `nixarchy-service-disable geforce-now` stops activation reinstalling
the Flatpak.

<a id="menu-guards-runs-the-menu-s-model-not-the-strings"></a>
## menu-guards runs the menu's model, not the strings (#1301)

Running a menu condition with `bash -c` cannot see a function the menu's own
guard batch defines first: the old check ran `omarchy-pkg-present x` against
the PATH command while the menu ran a pacman-backed function, so it passed
with the menu wrong. `checks.menu-guards` loads the tree's `MenuModel.js`,
builds the real guard script with it, runs it in two worlds that differ only
in what is on PATH (nothing installed, every asked-about name stubbed), and
judges rows with the model's `isVisible` and `isDisabled`.

The hole, stated: `Menu.qml` is not exercised. Dimming and blocked clicks are
QML, so only a human on a session sees them.

**bash spawned by node with a socket on stdin sources `/etc/bashrc`, and on
NixOS that resets PATH; `bash -l` sources `/etc/profile`, which does the
same.** A check that varies PATH must spawn bash with stdin ignored,
`--noprofile --norc` and an absolute path. Measured on p620: the "absent"
world found `/run/current-system/sw/bin/sdl-freerdp`.

## OpenSSH menu and login (#1611)

`sshd-login` checks key login and refusal of password and keyboard-interactive
login in a VM. `sshd-enable` checks the menu script's key gate and row changes;
row 23 reads `reference`'s script because the vm turns sshd on itself. Neither
check reaches a real menu click in a floating terminal or a key sshd will not
use because of `~/.ssh` permissions (§3).

<a id="menu-translations"></a>
## menu-translations (#2260)

What it checks:

- every menu row nixarchy adds has an entry in every locale Omarchy ships;
- every upstream row nixarchy retitles has one too, where an upstream catalog
  would otherwise put upstream's words back;
- the tree's merged catalogs carry our entries;
- a user's `extraEntries` retitle is dropped from the merged catalogs.

What it compares against, and why:

- **The raw `inputs.omarchy` menu, not the package's.** The package already
  adds `trigger.ask*`, `setup.local-ai` and `setup.remote*`, so comparing
  against it hid exactly the rows the report was about.
- **"Retitled" means only a field some upstream catalog translates for that
  id.** Comparing every field gave 132 rows, almost all description edits
  that no catalog overwrites.

What it cannot see:

- **One pin at a time.** A key one pin does not emit is allowed only while a
  nixarchy source still quotes the id, so a renamed or deleted row fails
  without needing the other pin's menu.
- **The user's own rows.** They are not ours to translate.
- **Whether a translation is good.** It is machine-written; the check only
  rejects missing or blank strings and the spec's named examples.

The fixture asserts that six rows from conditional blocks exist before
deriving anything. An option that stops applying would otherwise shrink the
required set silently.
