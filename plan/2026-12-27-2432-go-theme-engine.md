---
status: approved
issue: 2432
spec: spec/2026-12-27-2432-go-theme-engine.md
tiers:
  1: "standard — merge main and move the pin; the package build is the check"
  2: "standard — one new package with three source edits; upstream's Go tests and a new check cover them"
  3: "standard — the theme-set wrapper and the edits that stay on the shell version"
  4: "heavy — decides which browser policy files, read by every user, a theme change may write"
  5: "heavy — decides which program runs as root from the password dialog"
  6: "standard — five patches and three replacements moved to upstream's new lines, each held by an existing check"
  7: "standard — rows in the ledgers, each held by its own two-way check"
  8: "standard — session subtests for the theme change"
  9: "light — no code changes; the full check runs under both pins"
reviewers:
  - "codex (plan) — agent-team plan review"
  - "codex (diff) — agent-team diff review"
files:
  - intent/2026-12-27-2432-go-theme-engine.md
  - spec/2026-12-27-2432-go-theme-engine.md
  - plan/2026-12-27-2432-go-theme-engine.md
  - flake.nix            # the pin's two copies, and the new checks' entries
  - flake.lock
  - pkgs/omarchy/**
  - modules/**           # only where a new menu row or ledger row needs an answer
  - data/**
  - tests/**
  - .github/scripts/check-bin-ledger.py   # a class for the one command we compile
  - README.md            # the counts readme-counts.sh rewrites
  - docs/**              # the same counts, and patching.md's notes
dependencies:
  - flake.nix
  - flake.lock
---

# Plan: edge moves from quattro 237a63e to aae6cbc56, with the Go theme engine

Self-contained. All work is on `carry/2432-go-theme-engine`, off `origin/edge`, in
`/mnt/data/vmtest/wt-2432-go`. The target is quattro
`aae6cbc561c2224c3af1e0255a10a70373c82ff2` (28 December 2026), 244 commits after today's pin.

A scratch tree with stale edits made non-fatal built on that commit. Of the 127 checks that need no
VM, 111 passed and 16 failed. Steps 2 to 7 answer those 16; the VM checks have not run on it.

Decisions carried over from the spec:

- `builtins.pathExists "${src}/cmd/omarchy-theme/go.mod"` tells the Go version from the shell version.
  The shell version keeps today's edits, word for word. Every edit uses `--replace-fail`.
- The program is built with `buildGoModule`, no vendor hash and `CGO_ENABLED=0`, and installed as
  `share/omarchy/bin/omarchy-theme-core`. Its Go tests run in the build.
- Three Go edits: the shell's time limit, the Zed setter, and the icon theme rule.
- Everything else goes in the wrapper scripts. The program calls a wrapper on PATH only when that
  wrapper holds more than the one line `exec omarchy-theme-core <name> "$@"`; ours do.
- Browser policy: the wrapper passes only folders the user may write, and exits when there are none.
  The program's `root:root 644` rule stays, so the same theme applied twice writes the file twice.
- Password dialog: a bare command name is looked up in `/run/current-system/sw/bin` only.
- We do not wait for Omarchy's answer on discussion 25169. Each edit goes when upstream has it.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 Edge builds from a quattro commit with the Go engine, and publishes it | an `omarchy-edge` run ending `success` with `verify` and `main-pin` green | post-merge |
| O2 Changing the theme changes colours and wallpaper, for packaged themes and the user's own | the new `checks.session` subtest, and `checks.theme-backgrounds` | pre-merge |
| O3 A slow machine still waits long enough to show the new wallpaper | the new `checks.theme-switch`, with a shell that takes 4 s | pre-merge |
| O4 Zed follows the theme | `checks.theme-set-zed` | pre-merge |
| O5 Browser colours change only for users who turned that on; root's files are left alone | `checks.theme-gnome-gtk`, which runs `tests/theme-application.sh` | pre-merge |
| O6 Boot splash and login commands point to the NixOS configuration | `checks.quattro-boot-refusals` and `checks.omarchy-system` | pre-merge |
| O7 The stable release builds from the same code and behaves as before | step 9's run with `main`'s pin, and that tree's package compared with `main`'s | pre-merge |

## Steps

1. **Pin.** Merge `origin/main` (it merges cleanly today). In `flake.nix` set the `omarchy` input's
   commit and `omarchyVersion = "edge-20261228-aae6cbc"`, then `nix flake lock`.
   → verify by `nix eval --raw .#omarchy.version`, and by the build stopping at the first theme edit.
   Deps: none
   Traps: both copies of the pin move together (`carries.md` 1); commit before evaluating
   `flake-template`.
   Skills: nixarchy-contribute

2. **The program.** New `pkgs/omarchy/theme-core.nix`, called from `default.nix` when
   `cmd/omarchy-theme/go.mod` exists. `postPatch` holds the Go edits:
   - `set.go`, `shellIPC`: the limit is `OMARCHY_SHELL_IPC_TIMEOUT` plus one second when that parses
     as a duration, and 2 s otherwise.
   - `set.go`, `otherThemeCommands`: `"omarchy-theme-set-zed",` after `"omarchy-theme-set-obsidian",`.
   - `apps.go`, `cmdSetGnome`: read the current icon theme with `gsettings get`, strip the quotes,
     and set `Adwaita` only when it is empty, `Adwaita`, `hicolor` or starts with `Yaru`.
   - `theme_test.go`: `/bin/sleep` becomes coreutils' path.

   Two Go tests are added in the same phase, one for the limit and one for the icon theme.
   → verify by `nix build` of the program with its tests, and red by building without each edit.
   Deps: 1
   Traps: the install phase is near its byte budget, so new code goes in new files; a Go edit whose
   text is gone must stop the build.
   Skills: none

3. **The wrappers.** New `pkgs/omarchy/theme-core-ports.sh`, sourced on the Go version only. It
   installs the program and gives `omarchy-theme-set` two lines before its `exec`:
   `OMARCHY_SHELL_IPC_TIMEOUT` defaults to `10s`, and `OMARCHY_PACKAGED_THEMES_PATH` to
   `$packagedThemes`. The metadata comments stay. These edits move into the shell version's branch:
   `default.nix` 717-718 (time limit), 746-751 (copy mode and themes path), 796-802 (Zed) and
   `quattro-user-files.sh` 77-92 (icon theme). New `tests/theme-switch.sh` and `checks.theme-switch`
   run the real `omarchy-theme-set` against a stub shell that answers after 4 s, and require the
   wallpaper hand-over, not only the colours. The same run puts a recording `omarchy-theme-set-zed`
   on PATH and requires one call per change. `tests/icon-theme.nix` gets the program on its PATH.
   Two checks assume the shell version and change with the source:
   - `tests/theme-backgrounds.nix` refuses any read-only file in the staged theme. On Go, files stay
     `444` and are replaced by rename, so there it requires writable folders and three changes in a
     row, the last to a theme of the user's own.
   - `tests/theme-set-zed.nix` looks for the setter's name in the shell script. On Go it relies on
     the recorded call.

   → verify by `checks.{theme-switch,theme-backgrounds,theme-set-zed,icon-theme,retroarch-paths,user-migrations}`;
   red for `theme-switch` once without the limit edit and once without the Zed edit.
   Deps: 2
   Traps: a wrapper left at one line is skipped by the program, silently; `writeShellApplication` is
   not used here, because `bin/omarchy` reads the metadata.
   Skills: none

4. **Browser policy.** In `theme-core-ports.sh`, `omarchy-theme-set-browser` builds the folder list
   before its `exec`: `OMARCHY_BROWSER_POLICY_DIRS` when set, otherwise the same four folders the
   program defaults to. It keeps those that are folders, not links, and writable, exports the
   result, and exits 0 when none is left. The filter is `browser-theme-writable.sh`, unchanged. A
   build-time test compares the four folders with the program's own list. `default.nix` 1213-1217 moves into the shell branch;
   the edits to `omarchy-theme-set-browser-policy` (1218-1251) stay, because upstream has not
   changed that script. In `tests/theme-application.sh` the "writes its color once" line holds on the
   shell version only; on Go the content must be the same after the second run. The test also records
   each call of `omarchy-theme-set-browser-policy`: none when every folder is read-only, one when one
   is writable. A new case puts a `color.json` in a read-only folder and requires it untouched.
   → verify by `checks.theme-gnome-gtk`; red by leaving the wrapper as upstream ships it. The writer
   skips read-only folders by itself, so only the recorded call shows that failure.
   Deps: 3
   Traps: never loosen `root:root 644`; an empty variable means "use the defaults" to the program,
   so an empty list must exit instead.
   Skills: none

5. **Password dialog.** `picker-install-ports.sh` 47-51. The mapping of an absolute `/usr/bin/<name>`
   to the system profile moves before upstream's lookup, and the lookup becomes
   `PATH=/run/current-system/sw/bin type -P`. The rule that a terminal uses `sudo` stays. The old
   text keeps its edit when the lookup is absent. `tests/install-progress.nix` retargets the one
   system folder to a fixture and requires: a bare name found there runs from there;
   `/usr/bin/tailscale` still maps; a program only in the caller's PATH is refused with 127; one
   with the same name earlier in the caller's PATH does not win. The stub records the full path it
   was given. A session subtest repeats the refusal and the lookup on a real system.
   The same lookup finds `bash`, and upstream's removers now run one root shell that drops the
   package and then deletes, among others, `/var/lib/ollama` and `/etc/brave`. Here
   `omarchy-pkg-drop` fails first, because our `pacman` always does, so nothing is deleted. That
   becomes a tested rule: with recording stubs, the Ollama, 1Password, Dropbox, Tailscale and
   browser removers must exit non-zero and never reach `rm`.
   → verify by `checks.install-progress`; red three times: upstream's lookup fails the first case,
   the caller's PATH fails the last two, and a `pacman` that succeeds reaches `rm`.
   Deps: 1
   Traps: the caller's PATH must never be read; `/run/wrappers/bin` is not added.
   Skills: none

6. **Patches and replacements.** For the new source, beside the old where the stable tag needs it:
   - `902-notification-sender-close`: upstream now closes a card marked `resident`. Ours still
     closes a critical card its sender withdrew.
   - `904-notification-history-text`: `replayCount` reads `Store.HISTORY_TEXT_ROWS` at its new place.
   - `1625-agent-account-add-progress`: the same message, after upstream's `pin_desktop` and
     `ready_launch`.
   - `2113-webapp-remove*` and `2096-*`: `omarchy-webapp-remove-all` gained `--keep-listed <file>`,
     and `omarchy-remove-launcher-entry` goes through `omarchy-remove-app`.
   - `default.nix` 2126: the bar's indicator list gained `PasswordlessLogin` and `Dictation`;
     `SystemSwitch` stays first.
   - `agent-computer.sh`: `/usr/share/zoneinfo/zone.tab` becomes tzdata's path.
   - `default.nix` 2027: the splash script's new hash. Upstream only added a first try for a
     theme's shutdown picture, which nothing writes here, so `nixarchy-plymouth.script` stays.
   - `greetd-script-ports.sh`: `omarchy-theme-set-splash-picture`, new upstream, also points to the
     NixOS configuration, when it exists. It would otherwise ask for root and write the splash.
     `tests/quattro-boot-refusals.nix` calls it with valid arguments.

   → verify by `checks.{notification-store,agent-account-routing,provision-launchers,agent-computer,quattro-boot-refusals,omarchy-system}`;
   red by leaving each edit out alone. The scratch tree's failures are a baseline, not that proof:
   several stopped earlier, at the missing program.
   Deps: 1
   Traps: `patch --fuzz=0`; choose by the source, never by the branch (`carries.md` 3).
   Skills: nixarchy-contribute

7. **Ledgers.** Read each command before writing its reason.
   - `omarchy-theme-core` is compiled, so it is in neither upstream's `bin/` nor `nix-bin/`, and
     `check-bin-ledger.py` calls it `unknown`. It gets a class `built`, which needs a row and is
     accepted for no other command.
   - `data/bin-ledger.nix`: the three theme rows by source; `omarchy-remove-app`,
     `omarchy-remove-browser` and `omarchy-agent-account-add` for `pacman`; `omarchy-voxtype-local`
     for `systemctl --user`.
   - `data/menu-actions.nix`: `remove.service.ssh-agent`, `setup.security.ssh-agent`,
     `appearance.theme.install`, `appearance.theme.remove` and `install.ai.desktop.herdr` are stale
     here; `install.service.google`, `remove.ai.desktop.muse`, `remove.gaming.battlenet`,
     `remove.gaming.xbox-cloud`, `remove.service.google` and `remove.service.microsoft` are new.
   - `data/etc-overlay.nix`: `user@.service.d/29-omarchy-npu.conf` and `60-omarchy-yoga-be200.rules`.
   - `data/user-migrations.nix`: `1796972059`, `1798327487` and `1798390043`, `edge = "only"`.
     The rows for `1796126326` and `1796213685` are stale on the Go version only. Both pins still ship
     the same two migrations, so their ported behaviour stays and `checks.user-migrations` keeps it.
     `data/user-migration-commands.nix` drops `omarchy-theme-set-browser` and `omarchy-theme-set-icons`
     where the source no longer needs them.
   - `tests/home-links-quattro.nix`: the generated tile `mistral.svg`.

   The new dictation rows install through `omarchy-pkg-add-curated`; the menu must answer with the
   option or package to declare, and must not report success.
   → verify by `checks.{bin-ledger,menu-actions,etc-overlay,user-migrations-ledger,home-links-quattro}`;
   red is the scratch tree's output, and for `built` a second unknown command, which must still fail.
   Deps: 6
   Traps: `upstreamFile` and `upstreamMissing` tell the pins apart; `edge = "only"` in the menu
   ledger does not (#2226).
   Skills: nixarchy-contribute

8. **The desktop.** `tests/session.nix`: change to a packaged theme and then to a theme in
   `~/.config/omarchy/themes`, each with a wallpaper of one plain colour, and require the new
   colours in `current/theme/colors.toml` and the wallpaper's colour on the screen. The packaged
   theme's wallpaper exists only in the packaged themes path, not in Omarchy's own copy of the theme. The #2303 subtest
   talks to the shell directly and stays as it is.
   → verify by `checks.session` in CI on the branch; red by a commit on a separate branch that
   points the packaged themes path at an empty folder.
   Deps: 3, 4, 5
   Traps: `session` runs in CI only; every sleep needs a `# why:`; compare against the screen before
   the change, so an unchanged screen fails.
   Skills: nixarchy-contribute

9. **Both pins.** Run `.github/scripts/readme-counts.sh --fix`. Build every generated check that
   needs no VM on the branch, then again in a detached scratch tree with `main`'s pin. In that tree,
   compare the package's `share/omarchy/bin` with the one `origin/main` builds, and explain every
   difference. Run `nix fmt -- --ci`, `statix check .` and `deadnix --fail .`, and dispatch
   `build.yml` on the branch.
   → verify by both runs ending 0; name in Evidence what only CI can run.
   Deps: 7, 8
   Traps: capture the exit status before any `$(…)`; package builds wait for p620's install tests.
   Skills: nixarchy-contribute

## Post-merge

1. When no `omarchy-edge` run is in flight, push the branch to `edge-candidate` and dispatch with
   `from_candidate=true` and `dry_run=true`. If `origin/edge` has moved, merge it first.
2. When the dry run ends `success`, dispatch again without `dry_run`.
3. A run can end `success` without publishing, so also read `flake.nix` on `origin/edge` and find
   `aae6cbc`. Then tick O1 on #2432 with the run's link, and check whether #2281 closed.
4. Remove the scratch trees and their logs.

## Tests

The commands are in the steps. Each new case is shown failing before it passes, and that output goes
in Evidence.

## Rollback

Edge promotes only when `verify` passes, so a failed run leaves it on `237a63e`. After a promotion,
revert the carry on `edge-candidate` and dispatch again; machines roll back with
`nixos-rebuild --rollback`. Nothing here changes files in the person's home that the old version
cannot read.

## Deviations

- Step 7 also changes `.github/scripts/check-menu-actions.py`, which `files:` does not name. It read
  the compiled program as text, so every row that runs any of its subcommands looked like a remote
  command. It now reads the subcommand's function in `cmd/omarchy-theme`, and the whole source for `set`.
  With that, `appearance.theme.install`, `appearance.theme.remove` and `install.ai.desktop.herdr` are
  not stale on the Go version, so their rows stay as they were.
- Step 6 gives one more file the store's Python: `shell/Commons/InputMethodState.qml`, new in
  f327c2d, names `/usr/bin/python3`. The Arch path scan in `quattro-script-ports.sh` found it, and
  now skips `.frag` files, which name `qsb` in a comment only.
- `flake.nix` and `flake.lock` also take mcp-nixarchy back to v5.0.0, which `main` has (#2421). The
  merge 341ac7e6 had kept edge's older v4.0.1; no other locked input differs from `main` but Omarchy.
- Step 7's dictation check found a bug: Omarchy ships a script called `omarchy-dictation`, so
  `omarchy-pkg-add` and `omarchy-pkg-present` took the package of that name as installed. Both now
  look for its program, `dictate` (`pkgs/omarchy/nix-bin/`), and so does the menu's copy of the rule
  (`1301-pkg-has.new.js`), which `checks.menu-guards` compares with them.
- The diff review and the first CI run added four edits in `picker-install-ports.sh` and the tests:
  the Tailscale remover asks `omarchy-pkg-drop` before it touches a linked network; Google's
  installer, remover and menu rows follow the data folder `omarchy-webapp-install` uses; the desktop
  test accepts `compress`'s new usage line and lists three more unset-`XDG_DATA_DIRS` fallbacks; and
  `data/menu-exceptions.nix` explains Install > Google.
- `.github/workflows/build.yml` is outside `files:`. Its list of agent skills on edge still named
  upstream's phone skill, removed in quattro d4bc8cb, and lacked `omarchy-make-screensaver`, so the
  `omarchy` job failed on any edge build. One line now names what the built tree ships.
- The desktop test probed a drained notification after 16 s; quattro's cards live 16 s plus a
  one-second sweep. It now waits 20 s.
- Post-merge 1 and 2 dispatch with `candidate_ref=carry/2432-go-theme-engine` instead of pushing to
  `edge-candidate`: that branch held a failed run's leftovers, and replacing them needs a force push.
  The option keeps the branch's own pin, as `from_candidate` does.
- Step 7 adds a `pacmanFile` field to `check-bin-ledger.py`: stable's `omarchy-remove-browser` never
  calls pacman, so its `pacman` reason holds only where `bin/omarchy-remove-app` exists.
- Step 6 adds a case to `checks.provision-launchers`: nothing tested `--keep-listed`.

## Evidence

- 1: `nix eval --raw .#omarchy.drvPath` → evaluates on aae6cbc
- 2: `nix build` of `themeCore` with upstream's tests and ours → exit 0
- 2 red: `go test` without the limit edit → `a shell that answers after 3 s was given up on, with 10 s allowed`
- 2 red: `go test` without the icon rule → `icon theme "Papirus-Dark": set to Adwaita = true, want false`
- 3: `nix build .#checks.x86_64-linux.{theme-switch,theme-backgrounds,theme-set-zed,icon-theme}` → exit 0
- 3 red: `theme-switch` with a 2 s limit → `'Catppuccin' gave up on the wallpaper before the shell answered`
- 3 red: `theme-switch` without the Zed edit → `'Tokyo Night' did not reach the Zed setter exactly once`
- 3 red: `theme-backgrounds` with an empty packaged path → `'Tokyo Night' left no background, not even a generated one`
- 4: `nix build .#checks.x86_64-linux.theme-gnome-gtk` → exit 0
- 4 red: `theme-gnome-gtk` with upstream's wrapper → `the policy writer runs with nothing to write`
- 5: `nix build .#checks.x86_64-linux.install-progress` → exit 0
- 5 red: `install-progress` with upstream's lookup → `sudo-prompt docker: Not a system command: docker`
- 5 red: `install-progress` with the caller's PATH → `a program only in the caller's PATH: exit 0, sudo /build/stub/only-mine`
- 5 red: `install-progress` with a pacman that succeeds → `removing ai-ollama deleted files after pacman failed`
- 6: `nix build .#checks.x86_64-linux.{notification-store,agent-account-routing,provision-launchers,agent-computer,quattro-boot-refusals}` → exit 0
- 6 red: `notification-store` without 904 → `actual: 'sum h6', expected: ''`
- 6 red: `agent-account-routing` without 1625 → `case 9: missing fix in events output`
- 6 red: `provision-launchers` without the keep rule → `omarchy-X was unexpectedly hidden (keep-after)`
- 6 red: `agent-computer` with Arch's zone table → `an Arch path is left`
- 6 red: `quattro-boot-refusals` without the picture command → `omarchy-theme-set-splash-picture lost its refusal`
- 7: `nix build .#checks.x86_64-linux.{bin-ledger,menu-actions,etc-overlay,home-links-quattro}` → exit 0
- 7 red: `bin-ledger` with a second command classed built → `omarchy-other-core: the row says built and the build produces unknown`
- 7 red: `menu-actions` without a new row → `remove.service.google reaches omarchy-remove-app: pacman; omarchy-remove-service-google: home-rm`
- 7 red: `home-links-quattro` without the new tile → `unrecorded generated tiles: mistral.svg`
- 7 red: `menu-guards` without the menu's half of the dictation fix → `the menu says true, bin/omarchy-pkg-present says false`
- 7 red: `bin-ledger` on v4.6.3 without `pacmanFile` → `omarchy-remove-browser: carries a pacman reason and no longer calls it`
- 7 red: `install-progress` without the dictation fix → `[omarchy-dictation] already installed. Nothing to add`
- 5 red: `install-progress` with the prompt's lookup removed → `a program only in the caller's PATH: exit 0, sudo -- only-mine`
- 5 red: `install-progress` with upstream's Tailscale remover → `removing service-tailscale deleted files after pacman failed`
- 6 red: `provision-launchers` with upstream's Google commands → `Google's keyword went elsewhere`
- 7 red: `ledger-gate-fixtures.py` with the checker before the review → `a subcommand that starts one is: exit 0, wanted non-zero`
- 7 red: `install-progress` with the script rule instead of `dictate` → `an installed Omarchy Dictation is not seen`
- 8: `gh run view 52282374018` (build.yml at a0c96d4a) → success, `system-session` included
- 8 red: `session` with no packaged wallpapers (run 52282379170) → `changing to nord did not bring its wallpaper to the screen (delta 438)`
- 8 red: `session` without the 902 patch (run 52272512889) → `close-me-1032` still in live.json, `action timed out after 60.13 seconds`
- 9: `nix build --keep-going $(generated-checks.sh)` on aae6cbc → exit 0, 259 checks
- 9: `nix build --keep-going $(generated-checks.sh)` with `main`'s pin, v4.6.3 → exit 0, 259 checks
- 9: `diff -r` of `share/omarchy` on v4.6.3, `main` against this branch, store hashes removed, pictures left out → differences only from #2281's edits, already on edge, and this plan's package lookup and icon list
- O3: `nix build .#checks.x86_64-linux.theme-switch` → exit 0
- O4: `nix build .#checks.x86_64-linux.{theme-set-zed,theme-switch}` → exit 0
- O5: `nix build .#checks.x86_64-linux.theme-gnome-gtk` → exit 0
- O2: `gh run view 52282374018` → success; the desktop test changes theme and finds its colours and wallpaper
- O6: `nix build .#checks.x86_64-linux.{quattro-boot-refusals,omarchy-system}` → exit 0
- O7: `nix build --keep-going $(generated-checks.sh)` with `main`'s pin → exit 0, 259 checks

## Review triage

- codex-plan r1: 7 findings
- codex-plan r1 F1 [blocker] The browser wrapper filters what is checked, not where the writer writes; a second writable folder, or a root-owned file in a writable folder, can change => rejected: caller and writer apply the same writable-folder rule today and after, so the sets are equal unless the person sets the variable; the writer runs as the person, who already owns those folders (`modules/nixos.nix` 2456)
- codex-plan r1 F2 [blocker] `omarchy-theme-core set-splash-picture`, called directly, skips our replaced script => rejected: it is an internal command nothing here calls; as the user it stops at a missing `/usr/bin` path, and root can already write there. The missing test of the public command is added in step 6
- codex-plan r1 F3 The browser red passes with the wrapper removed, because the writer skips read-only folders => fixed (plan/2026-12-27-2432-go-theme-engine.md)
- codex-plan r1 F4 `theme-backgrounds` and `theme-set-zed` cannot pass on Go as written, and the Zed edit has no red => fixed (plan/2026-12-27-2432-go-theme-engine.md)
- codex-plan r1 F5 Step 7 misses two migration rows and the class of the compiled program => fixed (plan/2026-12-27-2432-go-theme-engine.md)
- codex-plan r1 F6 The removers' new root shells have no behaviour test => fixed (plan/2026-12-27-2432-go-theme-engine.md)
- codex-plan r1 F7 No edge dry run, and no check that edge was published => fixed (plan/2026-12-27-2432-go-theme-engine.md)
- codex-diff r1: 6 findings
- codex-diff r1 F1 [blocker] Three new unset-XDG_DATA_DIRS fallbacks would stop the session test's path scan => fixed (tests/session.nix)
- codex-diff r1 F2 [blocker] Removing Tailscale deletes a linked network before pacman refuses, and the test had none linked => fixed (pkgs/omarchy/picker-install-ports.sh)
- codex-diff r1 F3 Google's commands and menu rows ignore a moved data folder => fixed (pkgs/omarchy/picker-install-ports.sh)
- codex-diff r1 F4 A real Omarchy Dictation is reported missing => fixed (pkgs/omarchy/nix-bin/omarchy-pkg-present)
- codex-diff r1 F5 The password prompt's tests chose their rules from the file under test => fixed (tests/install-progress.nix)
- codex-diff r1 F6 The menu checker followed one theme subcommand only => fixed (.github/scripts/check-menu-actions.py)
