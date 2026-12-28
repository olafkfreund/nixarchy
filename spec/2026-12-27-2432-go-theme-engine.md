---
status: approved
issue: 2432
intent: intent/2026-12-27-2432-go-theme-engine.md
---

# Spec: Themes keep working on edge after Omarchy's move to Go

## Design

### What a prototype showed

Built from quattro `f327c2db5` with our nixpkgs' Go 1.27.4, and run against a read-only copy of the themes:

| Question | Result |
|---|---|
| Does it build without downloads? | Yes, standard library only |
| Three theme changes in a row from a read-only tree, unmodified | All succeed. Folders are created writable; files stay `444` and are replaced by rename |
| Shell takes 4 s, `OMARCHY_SHELL_IPC_TIMEOUT=10s`, unmodified | Falls back to colours only: the variable is ignored |
| The same with our time limit edit | The wallpaper transition is used |
| Is the Zed setter called? | Only with our edit |
| Upstream's Go tests | One fails, with and without our edits: it runs `/bin/sleep`, which NixOS lacks |

### 1. Build the program

When the source has `cmd/omarchy-theme/go.mod`, the package builds it with `buildGoModule`, no vendor hash
and `CGO_ENABLED=0`, and installs it as `omarchy-theme-core` beside the other commands in
`share/omarchy/bin`, so it reaches `bin/` like they do. `builtins.pathExists` decides, as for `hasPhone`
and `hasSplashGreeter`. Its Go tests run in the build, with `/bin/sleep` pointed at coreutils.

### 2. What happens to each edit

| Today, on the shell script | On the Go version |
|---|---|
| Wait 10 s, not 2 s | Go edit: `shellIPC` reads `OMARCHY_SHELL_IPC_TIMEOUT` and allows one second more. The `omarchy-theme-set` wrapper sets it to 10 s when the user has not |
| Call the Zed setter | Go edit: `omarchy-theme-set-zed` follows `omarchy-theme-set-obsidian` in the list |
| Find packaged themes in the store | No Go edit: the wrapper sets `OMARCHY_PACKAGED_THEMES_PATH`, which the program already reads |
| Copy without the store's modes | Not needed |
| Touch only browser policy folders the user may write | No Go edit: the wrapper passes only those folders in `OMARCHY_BROWSER_POLICY_DIRS`, and exits when there are none |
| Accept a policy file owned by the user | Not carried. The program's `root:root 644` rule stays as strict as upstream has it. Its only effect here is that the policy is written again when the same theme is applied twice |
| Splash and login commands (`greetd-script-ports.sh`) | Unchanged: it replaces the whole script and keeps the metadata lines, which the wrappers still have |

Every edit uses `--replace-fail`, inside the branch for the version it belongs to. The shell version keeps today's edits.

### 3. The rest of the move

Edge goes to the newest quattro commit that passes CI. The plan names that commit, after a trial build lists
every edit that no longer applies and every check that fails among the 36 files both sides changed. If one of
those needs a design decision, it comes back here first.

### 4. Added after the trial build: two decisions

The whole package built on `f327c2db5`; 16 of 127 checks that need no VM failed. Most need a refitted patch,
a ledger row or a test that knows the Go version, which is plan work. Two need a decision:

**The user's icon theme stays (a third Go edit).** Today we change `omarchy-theme-set-gnome` so a theme change
leaves an icon theme the user picked alone. The Go version always sets Adwaita, and our edit no longer finds
its line and only warns. `cmdSetGnome` in `apps.go` gets the same rule: it sets Adwaita only when the current
icon theme is empty, `Adwaita`, `hicolor` or starts with `Yaru`. Tried on the real program: unedited, Papirus
becomes Adwaita; edited, Papirus stays and Yaru-blue still becomes Adwaita. A wrapper cannot do this, because
the program sets colours and icons in one step.

**The password dialog finds NixOS programs.** `omarchy-sudo-prompt` now looks a bare command name up in
`/usr/bin` and `/usr/sbin` only, so that a program in a folder the user can write to never runs as root. NixOS
has almost nothing there, so commands given by name fail with "Not a system command". We point that lookup at
`/run/current-system/sw/bin`, which only root can change. The rule stays as strict as upstream has it: a
program that exists only in the user's own `PATH` is still refused. Our `/usr/bin/...` mapping stays, before it.

## Alternatives rejected

- **Keep the old shell scripts and ship them instead.** No port now, but we would own 18 scripts that upstream no longer maintains, and new theme features would be missing.
- **One patch file over the Go source.** Two one-place edits do not need it, and a patch breaks on nearby changes that do not matter.
- **Call the Zed setter from the user's `theme-set` hook.** No Go edit, but it writes into the user's own hook folder.
- **Let the password dialog search the caller's `PATH` again.** It would work, and undo upstream's protection against running a user's file as root.
- **Set the time limit in the session environment.** It would slow every other shell call that expects to give up after 2 s.
- **Wait for upstream.** Decided against in the intent.

## Coexistence

No option is added or changed. A user's own `OMARCHY_SHELL_IPC_TIMEOUT`, `OMARCHY_PACKAGED_THEMES_PATH` or
`OMARCHY_BROWSER_POLICY_DIRS` wins over ours; the folder filter then applies to the user's list.
Browser policy folders created by other NixOS modules stay untouched.

## Risks

- **Browser policy (edge and later stable).** A wrong filter could write where the user did not opt in, or stop writing where they did. The check covers both.
- **Password dialog.** A wrong lookup folder either breaks every action that asks for a password, or runs a user's file as root. The check covers both.
- **Read-only theme files.** They were `644` before. I found no Omarchy script that writes into the active theme's files, but a user's own script might.
- **The whole move is 225 commits.** The Go part is understood; the rest is not yet measured.
- **Stable.** The package code is shared, so a mistake in the version switch could reach v4.6.3. Its own checks run in the same CI.

## Verification

- O1: the edge workflow's dry run, then its real run, on the chosen commit; `edge` moves to it.
- O2: a check that runs the built program from the store through three theme changes, one of them a theme in the user's folder, and compares the active theme each time; `checks.session` for colours and wallpaper on a desktop.
- O3: the same check with a shell that answers after 4 s must use the wallpaper transition. Red: without the edit it falls back to colours only.
- O4: `checks.theme-set-zed` on both versions. Red: without the edit the setter is not called.
- O2, icon theme: `checks.icon-theme` on both versions. Red: without the edit Papirus becomes Adwaita.
- O5: the check runs the browser setter with one writable folder and one that is not. The policy command is called for the first, and nothing runs when only the second exists. Red: without the filter. `checks.session` covers the real policy file.
- O6: `checks.quattro-boot-refusals`.
- O1, password dialog: `checks.install-progress` runs a command found in the system folder, and one that exists only in the user's `PATH`, which must be refused. Red: without the edit the first is refused.
- O7: the `main-pin` job builds v4.6.3 from the same code and runs its checks.
