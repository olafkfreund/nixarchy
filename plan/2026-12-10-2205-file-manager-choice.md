---
status: draft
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
  3: "heavy — a hook that edits a user's file which screen sharing also reads; its invariant (every other line survives) needs a new check"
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
  - modules/file-chooser.sh      # new: the portal hook body
  - modules/AGENTS.md            # a short section the hook's Why: pointer names
  - tests/file-chooser.nix       # new: the hook's fixture check
  - tests/file-chooser/**        # new: its fixtures
  - tests/coexistence/fixtures.nix
  - tests/coexistence/default.nix
  - tests/options.nix
  - tests/coexist.nix
  - tests/session.nix
  - flake.nix                    # registers checks.file-chooser
  - docs/manual/configuration.md
  - CLAUDE.md                    # §2 lesson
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
- `chooserPortal` (`nullOr str`, default `null`): a post-boot hook rewrites
  only the `FileChooser=` line of `~/.config/xdg-desktop-portal/hyprland-portals.conf`,
  only while it reads the shipped `folio;gtk`, atomically. Every other line,
  `default=hyprland;gtk` above all (screen sharing), survives byte for byte.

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
| O5 nothing changes for a user who chooses nothing | step 7's same-tree `drvPath` comparison | pre-merge |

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
     `cfg.package.passthru.fileManager`, add a `runCommand` that greps the
     package's `share/dbus-1/services/*.service` for
     `^Name=org.freedesktop.FileManager1$`, refuses with a named error when
     there is no match or more than one, and installs the match as
     `share/dbus-1/services/org.freedesktop.FileManager1.service`.
   Expose the two launcher derivations (for example `let`-bound and passed
   through an internal option) so step 2 reuses them rather than writing them
   twice. → verify by `nix eval` of a configuration with and without the
   option (manager), then steps 4 and 7.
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

3. The portal hook. Create `modules/file-chooser.sh`, sourced after a shebang
   and PATH line from a new `modules/home.nix` post-boot hook beside
   `dock-pins` (~:2768), enabled only when
   `osConfig.programs.nixarchy.fileManager.chooserPortal != null`. It reads the
   wanted portal name from its first argument or a variable the hook sets.
   Behaviour, all of it asserted by the check:
   - file missing or empty: exit 0, write nothing;
   - the line is exactly `org.freedesktop.impl.portal.FileChooser=folio;gtk`:
     replace only that line with `…FileChooser=<name>;gtk`, via a temp file in
     the same directory and `mv`;
   - the line is anything else, or absent: exit 0, write nothing (the user's
     own choice wins);
   - already `<name>;gtk`: no write (idempotent).
   Log through `systemd-cat` as `dock-pins.sh` does. Add `tests/file-chooser.nix`
   (`runCommand`, shaped like `tests/dock-pins.nix`), with fixtures for each
   case above. For every case, assert the bytes of every other line are
   unchanged (`cmp` against an expected file), `default=hyprland;gtk`
   included. Register `checks.file-chooser` in `flake.nix`. Add a short
   `## file-chooser-2205` section to `modules/AGENTS.md` and a
   `# Why: modules/AGENTS.md#file-chooser-2205` pointer in the script.
   → verify by `nix build .#checks.x86_64-linux.file-chooser` (manager).
   Deps: 1.
   Traps: §1 (a content test is not an ownership test: if the file is a
   symlink, a home-manager link, leave it alone, and add a fixture for that);
   §5 (`set -e` does not reach inside `$(...)`; an EXIT trap reads its
   variables at exit); bash, not zsh (§1). No build in the codex sandbox.

4. `tests/coexistence/fixtures.nix`: add `file-manager-own`. It is a stand-in
   package (`pkgs.runCommand`) with `bin/standin-fm`, a desktop file
   `standin-fm.desktop`, and a `FileManager1` service named
   `share/dbus-1/services/org.example.StandinFm.FileManager1.service`, the
   non-standard name. The fixture sets all four options. Assertions in
   `tests/coexistence/default.nix`:
   - `inode/directory` is `standin-fm.desktop`;
   - the system path's `share/dbus-1/services/org.freedesktop.FileManager1.service`
     contains `Exec=` of the stand-in;
   - `${config.programs.nixarchy.tree}/bin/omarchy-launch-files{,-cwd}` resolve
     to scripts naming `standin-fm`, and some other `bin/` entry (for example
     `omarchy-menu`) still resolves into the package's tree;
   - the profile's `bin/omarchy-launch-files` is the stand-in's.
   `tests/options.nix`: cases for each of the four options in both states,
   following the file's existing case shape and shard rules (`options-shards`).
   → verify by `nix build .#checks.x86_64-linux.{coexistence,options-shards}`,
   then the `options-*` shards at the VM tier (manager).
   Deps: 1, 2.
   Traps: the `options-*` shards peak at about 11.5 GB RSS: VM tier gate (§6).
   §1: a fixture must be able to fail, so the manager runs the red proof.

5. Manager. In `tests/coexist.nix`, give the machine the stand-in from step 4
   (shared through a small file both tests import, not copied). The stand-in's
   binary opens a window with a known class: a tiny GTK or foot-based window
   is enough, and its own service answers
   `org.freedesktop.FileManager1.ShowItems` by writing a marker. Subtests, in
   the booted session:
   - read Hyprland's own PATH: `hyprctl dispatch 'hl.dsp.exec_cmd(...)'`
     writes `command -v omarchy-launch-files` to a file, which must be the
     tree's stand-in launcher;
   - press the binding path: dispatch `omarchy-launch-files` through the
     compositor and wait for the stand-in's window class (not `folio`);
   - `gdbus call --session` to `org.freedesktop.FileManager1.ShowItems`
     reaches the stand-in (the marker appears);
   - `xdg-mime query default inode/directory` is `standin-fm.desktop`;
   - after the post-boot hook, the portal file has
     `FileChooser=<name>;gtk`, and `default=hyprland;gtk` is still its line.
   In `tests/session.nix`, the existing launcher subtest (~:2470) gains the
   same compositor-PATH resolution for the default: `omarchy-launch-files`
   resolved in Hyprland's own environment is `$OMARCHY_PATH/bin`'s.
   → verify by `nix build .#checks.x86_64-linux.{coexist,session}` (VM tier).
   Deps: 2, 3, 4.
   Traps: §6 VM tier: no self-hosted runner busy, at most two local VMs;
   evaluate once and build `'<drv>^*'` (§5, background builds). The session
   re-reads service files only at login: the stand-in is in the machine's
   config from boot, so this is not a mid-session change.

6. `docs/manual/configuration.md`: a "Use another file manager" section. It
   shows the four options with a stand-in name. It says the change takes
   effect at the next login, that `desktop` must be the file's real id, and
   that a user-level `~/.config/mimeapps.list` entry beats the system
   default. It names what still reaches Folio: the Dropbox panel (upstream's,
   linking omacom/omarchy#10478) and the dock pin (one click to change). And
   it says `command` must accept a directory argument for the `-cwd` key.
   `CLAUDE.md` §2 gets one paragraph: a `buildEnv` model of PATH said a profile
   script wins, Hyprland's `envs.lua` prepends `$OMARCHY_PATH/bin`, and only a
   booted check reading the compositor's PATH could tell (#2205).
   → verify by `nix build .#checks.x86_64-linux.docs-lists` (manager).
   Deps: none.
   Traps: CLAUDE.md "put it in the section it belongs to": §2, appended,
   never inserting a section.

7. Manager. O5: in this tree, check `modules/apps.nix` and `modules/nixos.nix`
   out of `origin/main` beside the new ones, and compare
   `programs.nixarchy.tree` and `system.path` `drvPath`s for `vm-toplevel`'s
   configuration: they must be equal (§5, never across commits). §1 red proofs:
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

None yet.

## Evidence

## Review triage
