---
status: approved
issue: 2205
spec: spec/2026-12-10-2205-file-manager-choice.md
coders:
  1: "codex — the owner names Codex and agy as coders (codex-agy-as-team); module code with a precise spec, no build needed"
  2: "codex — same reason; one function in modules/apps.nix"
  3: "codex — same reason; a script plus its fixture check"
  4: "codex — same reason; fixtures and option cases"
  6: "codex — same reason; documentation"
tiers:
  1: "standard — a new option and three uses of it in modules/nixos.nix, with regression checks (options, coexistence)"
  2: "standard — the bin/ mirror in omarchyTree, local new logic, checked by the coexistence fixture and the booted check"
  3: "heavy — an activation script that edits a user's file which screen sharing also reads; its invariants (every other line survives, a user's value or link is never touched) need a new check"
  4: "standard — new fixtures and option cases"
  5: "heavy — a booted VM check that has to read the compositor's own PATH, the layer the earlier reply never tested"
  6: "light — documentation, checked by docs-lists"
  7: "standard — drvPath comparison, red proofs and the full local tier"
reviewers:
  - "codex (plan): plan reviewer under agent-team mode; steps 3 and 5 are heavy"
  - "agy (diff): diff reviewer from a provider other than the implementer; content pasted inline, its sandbox cannot see /mnt/data"
files:
  - modules/nixos.nix
  - modules/apps.nix
  - modules/home.nix
  - modules/file-chooser.sh      # new: the activation script for the chooser line
  - modules/AGENTS.md            # a short section the script's Why: pointer names
  - tests/file-chooser.nix       # new: the script's fixture check
  - tests/file-chooser/**        # new: its fixtures
  - tests/coexistence/fixtures.nix
  - tests/coexistence/default.nix
  - tests/options.nix
  - tests/coexist.nix
  - tests/file-manager-standin.nix   # new: the stand-in both coexistence and coexist import
  - tests/session.nix
  - flake.nix                    # registers checks.file-chooser
  - docs/manual/configuration.md
  - AGENTS.md                    # §2 lesson (CLAUDE.md is a symlink to it)
  - plan/2026-12-10-2205-file-manager-choice.md
dependencies: []
---

# Plan: a user's chosen file manager takes over everywhere Folio is wired in

Approved decisions (spec): a new `programs.nixarchy.fileManager` submodule,
issue #2205's proposal 1. Every default is the pin's own, so `{ }` builds the
same `omarchyTree` and `system.path` as today.

- `desktop` (`nullOr str`, default `pin.fileManagerDesktop`): feeds today's
  `mkDefault` `inode/directory` line.
- `command` (`nullOr str`, default `null`): when set, `omarchyTree` mirrors
  `bin/` entry by entry and writes its own `omarchy-launch-files{,-cwd}` running
  `uwsm-app -- <command>` (`-cwd` appends `"$(omarchy-cmd-terminal-cwd)"`). The
  same two scripts also go into `environment.systemPackages` at normal priority.
- `service` (`nullOr package`, default `pin.fileManager`, `null` only when the
  pin has none): when it is not the pin's package, a normal-priority
  `runCommand` installs the package's one `.service` with
  `Name=org.freedesktop.FileManager1` under that standard file name. It fails
  the build, naming the package, if there is none.
- `chooserPortal` (`nullOr str`, default `null`): the Home Manager activation,
  right after `seed_dir`, owns the `FileChooser=` line of
  `~/.config/xdg-desktop-portal/hyprland-portals.conf`. It runs before the session,
  so the portal reads it at first start. The line is nixarchy's while it reads
  the shipped `folio;gtk` or the value recorded in
  `~/.local/state/nixarchy/file-chooser`. It is set to `<name>;gtk`, or back to
  `folio;gtk` when the option returns to `null`. Any other value, and a
  symlinked file, is the user's and is never touched. Writes are atomic, and
  every other line (`default=hyprland;gtk` above all, which screen sharing
  reads) survives byte for byte.

Rejected (spec): an `o.rebind` recipe, an env-var or `/etc` patch to the shared
launcher, a filtered `folio`, `service = null`, `cwdTemplate`, and a dock-pin
rewrite. The Dropbox panel stays upstream's.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a user's own config makes another file manager answer folders, FileManager1, both keys and the chooser | `checks.coexist` with the stand-in (step 5) | pre-merge |
| O2 a booted check sees each of the four, compositor PATH included, and fails on a fallback to Folio | step 5's red proof, plus `checks.file-chooser` and `checks.coexistence` | pre-merge |
| O3 the manual has the recipe with its caveats and the remaining Folio callers | `docs/manual/configuration.md` section; `checks.docs-lists` | pre-merge |
| O4 the thread is corrected and the contributor thanked | issue comment 7592979736; PR link posted on merge | post-merge |
| O5 nothing changes for a user who chooses nothing | step 7: `omarchyTree` drvPath equal; `system.path` differs only in the options index (`nix-diff`) | pre-merge |

## Steps

1. `modules/nixos.nix`: declare `programs.nixarchy.fileManager` (four options,
   as above, each with a description naming what it reaches, and `-cwd`'s
   directory-argument assumption under `command`). Wire them up:
   - change the `inode/directory` source at ~:2740 from
     `cfg.package.passthru.fileManagerDesktop` to `cfg.fileManager.desktop`,
     keeping the existing `!= null` guard and `mkDefault`;
   - when `cfg.fileManager.command != null`, add the two launcher scripts
     (`pkgs.writeShellScriptBin`, `exec setsid uwsm-app -- …`) to
     `environment.systemPackages`, normal priority;
   - when `cfg.fileManager.service` is neither `null` nor
     `cfg.package.passthru.fileManager`, add a `runCommand` that finds the
     package's `share/dbus-1/services/*.service` files containing the exact
     line `Name=org.freedesktop.FileManager1` (`grep -Fxl`, so the dots are
     literal), refuses with a named error when there is no match or more than
     one, and installs the match as
     `share/dbus-1/services/org.freedesktop.FileManager1.service`.
   Add an assertion: `service` may be `null` only when
   `cfg.package.passthru.fileManager` is `null` (spec: no "no provider" on a
   Folio pin). Expose the two launcher derivations (for example `let`-bound and passed
   through an internal option) so step 2 reuses them rather than writing them
   twice. Keep them independent of `cfg.tree` and of the merged package
   list, so no cycle. → verify by `nix eval` of a configuration with and without the
   option (manager), forcing both `programs.nixarchy.tree.drvPath` and
   `system.path.drvPath` in the configured evaluation so a cycle cannot hide
   behind laziness. Then steps 4 and 7.
   Deps: none.
   Traps: §7 (`mkDefault` on scalars, plain assignment on lists); Mode A (all
   under `mkIf cfg.enable` as the surrounding code is); §5 (an agent hook may
   run `nixpkgs-fmt`, so the manager runs `nix fmt`; in `''` strings `$` needs
   no backslash, and `${` is escaped as `''${`). No build in the codex sandbox.

2. `modules/apps.nix:1471` `omarchyTree`: when `cfg.fileManager.command != null`,
   do not link `$src/bin` whole. `mkdir $out/bin`, link every entry of
   `$src/bin` except `omarchy-launch-files` and `omarchy-launch-files-cwd`, and
   link those two from step 1's launcher derivations. When `command` is `null`,
   the script text must be byte-identical to today's, so the derivation does
   not change (O5). → verify by step 4's fixture and step 7's comparison.
   Deps: 1.
   Traps: `shopt -s dotglob` is already on, so dotfiles in `bin/` are covered;
   symlinks, not copies (the tree is large); same traps as step 1.

3. The chooser line. Create `modules/file-chooser.sh`, run from the
   `nixarchySeed` activation (`modules/home.nix:1236`) right after
   `seed_dir "${omarchyPath}/config" …` (~:1295), with the wanted value
   (`<name>;gtk`, or empty for `null`) and the state path as arguments. It is
   not a post-boot hook: `autostart.lua` starts the shell before the hooks
   run, and the portal could read the old line first (Codex plan review F1).
   It writes a value only when
   `(osConfig.programs.nixarchy.enable or false) && (osConfig.programs.nixarchy.fileManager.chooserPortal or null) != null`.
   When the state file exists, it also runs with an empty value, so a return
   to `null` restores `folio;gtk`. Behaviour, all of it asserted by the check:
   - the file is missing or empty, or is a symlink: exit 0, no write;
   - the `FileChooser=` value is `folio;gtk` or equals the state file's
     recorded value: set it to the wanted value (`folio;gtk` when empty), then
     record the new value, or remove the state file when restoring. Write via
     a temp file in the same directory and `mv`;
   - any other value, or no such line: exit 0, no write;
   - already the wanted value: no write (idempotent).
   Add `tests/file-chooser.nix` (`runCommand`, shaped like
   `tests/dock-pins.nix`) with fixtures for: shipped to A; A to B; A to `null`;
   a user's own value with A wanted; a symlink to identical content; a missing
   file; already-A. For each no-write case, assert the inode and mtime are
   unchanged and that a symlink still points at its target. For each write
   case, `cmp` every other line against the expected file,
   `default=hyprland;gtk` included. Register `checks.file-chooser` in
   `flake.nix`. Add a short `## file-chooser-2205` section to
   `modules/AGENTS.md`, and a `# Why: docs/internals/modules/lessons.md#file-chooser-2205`
   pointer in the script.
   `tests/options.nix` covers the guard: no write for a standalone Home
   Manager configuration, and none with the system module disabled and the
   option set.
   → verify by `nix build .#checks.x86_64-linux.file-chooser` (manager).
   Deps: 1.
   Traps: §1 (a content test is not an ownership test, hence `-L` before
   `cmp`); §5 (`set -e` does not reach inside `$(...)`; an EXIT trap reads its
   variables at exit; the write goes through Home Manager's `run` wrapper, so
   a dry run writes nothing); bash, not zsh (§1). No build in the codex
   sandbox.

4. `tests/file-manager-standin.nix` (new): the stand-in package
   (`pkgs.runCommand`) with `bin/standin-fm` (it records its arguments to
   `/tmp/standin-fm.args` and opens a `foot --app-id standin-fm` window),
   `share/applications/standin-fm.desktop`, and a `FileManager1` service under
   the non-standard name
   `share/dbus-1/services/org.example.StandinFm.FileManager1.service`, whose
   `Exec=` writes `/tmp/standin-fm.dbus`. A second package carries a
   near-miss service (`Name=org.freedesktop.FileManager1X`), for the refusal
   case. `tests/coexistence/fixtures.nix` adds `file-manager-own`: the
   stand-in in `environment.systemPackages` (the user installs the binary and
   desktop entry, as the manual says), with
   `fileManager = { desktop = "standin-fm.desktop"; command = "standin-fm"; service = standin; chooserPortal = "gtk"; }`. Assertions in
   `tests/coexistence/default.nix`:
   - `inode/directory` is `standin-fm.desktop`;
   - the system path's `share/dbus-1/services/org.freedesktop.FileManager1.service`
     contains `Exec=` of the stand-in;
   - `${config.programs.nixarchy.tree}/bin/omarchy-launch-files{,-cwd}` resolve
     to scripts naming `standin-fm`, and some other `bin/` entry (for example
     `omarchy-menu`) still resolves into the package's tree;
   - the profile's `bin/omarchy-launch-files` is the stand-in's;
   - with the near-miss package as `service`, the service copy refuses with
     the named error. `builtins.tryEval` cannot catch a build failure, so this
     is a `runCommand` that runs the copy script against the near-miss and
     expects exit 1.
   `tests/options.nix`: cases for each of the four options in both states,
   following the file's existing case shape and shard rules (`options-shards`),
   plus the assertion that `service = null` on a Folio pin is refused.
   → verify by `nix build .#checks.x86_64-linux.{coexistence,options-shards}`,
   then the `options-*` shards at the VM tier (manager).
   Deps: 1, 2.
   Traps: the `options-*` shards peak at about 11.5 GB RSS: VM tier gate (§6).
   §1: a fixture must be able to fail, so the manager runs the red proof.

5. Manager. `tests/coexist.nix` imports the stand-in and sets the same four
   options as step 4's fixture. Subtests, in the booted session:
   - Hyprland's own PATH: `hyprctl dispatch 'hl.dsp.exec_cmd(...)'` writes
     `command -v omarchy-launch-files` and `-cwd`, unresolved. Each must be
     `$OMARCHY_PATH/bin/…`, with the stand-in launcher as its target;
   - both bindings: dispatch the two binding actions through the compositor
     (the Lua binding path, not the bare name). The plain one opens a window
     with class `standin-fm`, and no window has class `folio`. For the `-cwd`
     one, first open a terminal in a known directory and focus it; the
     stand-in's recorded arguments must be that directory;
   - `gdbus call --session` to `org.freedesktop.FileManager1.ShowItems`
     creates `/tmp/standin-fm.dbus`;
   - `xdg-mime query default inode/directory` is `standin-fm.desktop`;
   - the chooser: on the first login, run `session.nix`'s `portalProbe`
     (moved to a shared file, or imported). A window of the GTK portal
     backend appears, and none of class `folio-chooser`. The portal file
     still has `default=hyprland;gtk`.
   In `tests/session.nix`, the existing launcher subtest (~:2470) gains the
   same compositor-PATH resolution for the default: `omarchy-launch-files`
   resolved in Hyprland's own environment is `$OMARCHY_PATH/bin`'s.
   → verify by `nix build .#checks.x86_64-linux.{coexist,session}` (VM tier).
   Deps: 2, 3, 4.
   Traps: §6 VM tier: no self-hosted runner busy, at most two local VMs.
   Evaluate once and build `'<drv>^*'` (§5, background builds). The stand-in
   is in the machine's config from boot, so this is not a mid-session change.

6. `docs/manual/configuration.md`: a "Use another file manager" section. It
   shows the four options with a stand-in name. It says the change takes
   effect at the next login, that `desktop` must be the file's real id, and
   that a user-level `~/.config/mimeapps.list` entry beats the system
   default. It names what still reaches Folio: the Dropbox panel (upstream's,
   linking omacom/omarchy#10478) and the dock pin (one click to change). And
   it says `command` must accept a directory argument for the `-cwd` key.
   It says the binary and desktop entry must be installed
   (`environment.systemPackages`), and the chooser backend registered
   (`xdg.portal.extraPortals`); the options only point at them. For
   `service`, the package's file may have any name: its `Name=` must be
   exactly `org.freedesktop.FileManager1`, and nixarchy installs it under the
   standard name.
   `AGENTS.md` §2 (`CLAUDE.md` is a symlink to it) gets one paragraph: a `buildEnv` model of PATH said a profile
   script wins, Hyprland's `envs.lua` prepends `$OMARCHY_PATH/bin`, and only a
   booted check reading the compositor's PATH could tell (#2205).
   → verify by `nix build .#checks.x86_64-linux.docs-lists` (manager).
   Deps: none.
   Traps: CLAUDE.md "put it in the section it belongs to": §2, appended,
   never inserting a section.

7. Manager. O5: make a scratch tree with `git worktree add --detach` (§5: not
   `cp -a`) at this branch, and copy `origin/main`'s `modules/` into it, so
   the old and new modules are evaluated from one source tree with the same
   inputs. Evaluate `vm-toplevel`'s configuration in both trees and print
   both `programs.nixarchy.tree.drvPath`s, which must be equal, and both
   `system.path.drvPath`s. `nix-diff` the latter: the only difference allowed
   is the options index (`modules/apps.nix:232`). Repeat with a pin whose
   `hasFiles` is false, so the null defaults evaluate. §1 red proofs:
   - step 2: link `bin/` whole again → the coexistence fixture and the
     `coexist` window-class subtest fail;
   - step 3: replace the whole file instead of the line → `file-chooser` fails
     on `cmp`;
   - step 1's FileManager1: drop the copy → the coexistence and `coexist`
     FileManager1 assertions fail.
   Then the full local tier (§6): every `generated-checks.sh generated` target,
   `nix fmt -- --ci`, `statix`, `deadnix`, `readme-counts.sh --check`.
   Deps: 1-6.
   Traps: §5 (`git checkout HEAD -- <path>`, not `git checkout -- <path>`,
   after an `git add -A`; prove the break landed with `git diff`).

## Post-merge

1. Comment on #2205 with the merged PR and the option snippet, and ask the
   reporter to confirm on Strata. Close the issue only after that.
2. The change reaches the hosts with edge's next merge of `main`, then a
   nixos_config edge bump.

## Tests

- `nix build .#checks.x86_64-linux.{file-chooser,coexistence,options-shards,docs-lists}` (cheap tier).
- `nix build .#checks.x86_64-linux.{options-system,options-home,options-microvm,options-files}` (VM tier: about 11.5 GB each).
- `nix build .#checks.x86_64-linux.{coexist,session}` (VM tier).
- Every `generated-checks.sh generated` target; `nix fmt -- --ci`; `statix check`; `deadnix --fail`.

## Rollback

Revert the squash commit. The option disappears, and a configuration that set
it fails to evaluate with "option does not exist". The release notes for the
version that ships it say so.

## Deviations

- Step 4: `tests/file-manager-standin.nix` is a helper that `checks.coexistence` and `checks.coexist` import, not a check, so `checks.test-registration` flagged it; it joins that check's `exempt` list in `tests/test-registration.nix`, which is not in `files:`.
- Step 1: Folio's service file is `org.omarchy.folio.FileManager1.service`, not the standard name, so the standard-name copy did not shadow it. `system.path` held three providers of `org.freedesktop.FileManager1` and dbus-broker kept whichever it read first (found by step 7's red proof, which stayed green with the copy dropped). When `service` is chosen, `environment.extraSetup` now removes every other file with that exact `Name=` from `system.path`, and `checks.coexistence` asserts exactly one provider.
- Step 5: `portalProbe` moved out of `tests/session.nix` into a new `tests/portal-probe.py`, which both `session.nix` and `coexist.nix` read. The step allowed "moved to a shared file"; the file was not in `files:`.

## Evidence

- 1: `nix eval --impure --file eval-2205.nix` (reference config, off and with all four options; forces tree and system.path drvPaths) → no cycle; off: launchers [], inode/directory folio.desktop; on: both launchers, org.gnome.Nautilus.desktop
- 1: `nix build` of nixarchy-file-manager-service with service = pkgs.nautilus → share/dbus-1/services/org.freedesktop.FileManager1.service containing Name=org.freedesktop.FileManager1
- 1: assertions with service = null on the Folio pin → "programs.nixarchy.fileManager.service may be null only when the selected Omarchy package has no file manager."
- 1: `statix check modules/nixos.nix` → exit 0 (first run flagged repeated `programs` keys; launchers moved into the existing block)
- 2: `nix eval --impure --file eval-2205.nix` → command null: tree drvPath mnlwwlbjf46a…-nixarchy-omarchy-tree.drv, the same as before step 2; command set: kb808n7ww60j…
- 2: `nix build` of the command-set tree → bin/ holds 713 entries, as upstream does; omarchy-launch-files{,-cwd} link to the step-1 launchers (`exec setsid uwsm-app -- nautilus --new-window "$(omarchy-cmd-terminal-cwd)"`)
- 3: `nix build .#checks.x86_64-linux.file-chooser` → exit 0 (fixtures: shipped→A, A→B, A→null, user value, symlink, missing, already-A)
- 3 red: `nix build .#checks.x86_64-linux.file-chooser` with `! -L $file` removed from modules/file-chooser.sh → exit 1, `symlink changed hyprland-portals.conf`
- 3 red: `nix build .#checks.x86_64-linux.file-chooser` with the state-file ownership test replaced by `true` → exit 1, `user-value changed hyprland-portals.conf`
- 3: `nix build .#checks.x86_64-linux.options-home` → exit 0, `fileChooserActivation: on=1 off=`
- 3 red: `nix build .#checks.x86_64-linux.options-home` with the osConfig enable guard replaced by `true` → exit 1, `fileChooserActivation: on=1 off=1`
- 3: `nix build .#checks.x86_64-linux.{options-shards,why-pointers,grep-q-pipefail}` → exit 0, `225 cases, each in exactly one shard`
- 4: `nix build .#checks.x86_64-linux.{coexistence,options-shards,options-system}` → exit 0; `file-manager-own: profile FileManager1 service is the stand-in`, `tree and profile launchers are the stand-in`, `file-manager-near-miss: refused the near-miss service`; `230 cases, each in exactly one shard`; fileManagerDesktop, fileManagerCommand, fileManagerService, fileManagerChooserPortal, fileManagerServiceNullRefusal all `on=1 off=`
- 4 red: `nix build .#checks.x86_64-linux.coexistence` with `grep -Fxl` loosened to `grep -l` in the service copy → exit 1, `file-manager-near-miss: FAIL expected the named refusal and exit 1, got exit 0`
- 4 red: `nix build .#checks.x86_64-linux.coexistence` with the tree's launcher swap removed → exit 1, `file-manager-own: FAIL launcher or upstream menu link in the tree or profile`
- 6: `nix build .#checks.x86_64-linux.{docs-lists,doc-options,why-pointers}` → exit 0, `168 programs.nixarchy.* paths quoted in prose, all of them real`
- 5: `nix build '<coexist drv>^*'` (kv38pb2b…) → exit 0; `#2205: the chooser is GTK's, and screen sharing's default line is intact`, `#2205: Hyprland's PATH resolves both launchers to the stand-in's`, `#2205: both bindings open the stand-in, the cwd one in the terminal's directory`, `#2205: FileManager1 and inode/directory reach the stand-in`
- 5: `nix build '<session drv>^*'` (hf2p5k7d…) → exit 0; the compositor-PATH subtest ran for omarchy-launch-files and omarchy-launch-editor
- 7 red: `nix build '<coexist drv with the copy dropped>^*'` (b70rnfz1…, before the extraSetup fix) → exit 0, stayed green: dbus-broker kept the stand-in's own `org.example.StandinFm.FileManager1.service`; journal: `Ignoring duplicate name 'org.freedesktop.FileManager1' in service file …/org.omarchy.folio.FileManager1.service`
- 1 red: `nix build .#checks.x86_64-linux.coexistence` with the one-provider assertion and no extraSetup → exit 1, `FAIL 3 FileManager1 providers on the system path` (org.example.StandinFm…, org.freedesktop…, org.omarchy.folio…)
- 1: `nix build .#checks.x86_64-linux.coexistence` with extraSetup → exit 0, `file-manager-own: one FileManager1 provider on the system path`
- 7 red: `nix build '<coexist drv with step 2's launcher swap removed>^*'` (3rz4hisn…) → exit 1, `grep -q standin-fm $(readlink -f …-nixarchy-omarchy-tree/bin/omarchy-launch-files)` failed
- 5: `nix build '<coexist drv>^*'` (769v45w5…, with the one-provider fix) → exit 0, all four `#2205:` lines
- 7 red: `nix build '<coexist drv with the copy dropped>^*'` (2s6a7wp8…, with the one-provider fix) → exit 1, the FileManager1 subtest `action timed out after 30.51 seconds`
- 7 red: `nix build .#checks.x86_64-linux.file-chooser` with the whole file replaced by the one line → exit 1, `hyprland-portals.conf expected-a differ: char 1, line 1`
- O5: scratch tree (`git worktree add --detach`, origin/main's modules/, committed), `nixosConfigurations.vm`: `programs.nixarchy.tree.drvPath` mnlwwlbjf46a… in both; `nix-diff` of system.path (0b499z33… vs g2pv3nva…) → one input differs, `nixarchy-vm`, by `flakeUrl=github:olafkfreund/nixarchy/<rev>` only
- O5: the same with a simulated Folio-less pin (passthru hasFiles/fileManager/fileManagerDesktop null) → tree drvPath equal, inode/directory unset, no failed assertion in either tree
- 7: full local tier (`generated-checks.sh generated` plus options-{system,home,microvm,files}, coexistence, coexist, session; `--keep-going`) → one failure, `test-registration`: `tests/file-manager-standin.nix` imported by no checks entry; `readme-counts.sh --check`, `nix fmt -- --ci`, deadnix, statix → exit 0
- 7: `nix build .#checks.x86_64-linux.test-registration` with the helper exempt → exit 0, `255 imports, 259 files, 4 exempt`
- 1: `nix eval` of reference with chooserPortal = "" and "gtk;evil" → `is not of type null or string matching the pattern [A-Za-z0-9._-]+`; "gtk" → the activation passes `gtk`
- 7: full local tier rerun on e28fdc9f (generated checks plus options-{system,home,microvm,files}, coexistence, coexist, session; `--keep-going`) → exit 0, no failed builds
- 3: `nix build .#checks.x86_64-linux.file-chooser` with the linked-dir and read-only-dir fixtures → exit 0
- 3 red: same, with `! -L $dir` dropped → exit 1, `linked-dir changed linked-target/hyprland-portals.conf`
- 3 red: same, with `-w $dir` dropped → exit 1, `mktemp: failed to create file via template 'ro/hyprland-portals.conf.XXXXXX': Permission denied`
- 7: full local tier rerun after Codex's PR fix (generated checks plus options-{system,home,microvm,files}, coexistence, coexist, session) → exit 0; `nix fmt -- --ci` → exit 0

## Review triage

- codex-plan r1: 7 findings
- codex-plan r1 F1 [blocker] a post-boot hook can rewrite the chooser line after the portal read it, and reading the file proves nothing => fixed (2af8c374: set at activation; step 5 opens a real chooser)
- codex-plan r1 F2 the HM guard breaks standalone evaluation and ignores the system enable flag => fixed (step 3 guard and options cases)
- codex-plan r1 F3 no runtime proof for the -cwd binding => fixed (step 5 presses both bindings and checks the directory argument)
- codex-plan r1 F4 O5 construction unspecified, and system.path carries the options index => fixed (2af8c374 restates O5; step 7 method)
- codex-plan r1 F5 fixture and manual omit installation; regex dots; no near-miss case => fixed (steps 1, 4, 6)
- codex-plan r1 F6 no-write needs inode/mtime and symlink checks; A to B to null transitions => fixed (2af8c374 state file; step 3 fixtures)
- codex-plan r1 F7 shared fixture file and CLAUDE.md missing from files: => fixed (files: lists tests/file-manager-standin.nix and AGENTS.md)
- agy-diff r1: 2 findings
- agy-diff r1 F1 chooserPortal accepts "" and writes `;gtk` => fixed (chooserPortal is nullOr (strMatching "[A-Za-z0-9._-]+"))
- agy-diff r1 F2 tests/portal-probe.py is not in files: => rejected: recorded under Deviations (step 5)
- codex-pr r1: 1 finding
- codex-pr r1 F1 a Home Manager-linked xdg-desktop-portal directory holds a plain file, so the leaf -L test passes and mktemp fails activation => fixed (file-chooser.sh skips a linked or unwritable directory; two fixtures)
