---
status: approved
issue: 2113
spec: spec/2026-12-04-2113-web-app-removal.md
coders:
  1: "codex — implement the shared launcher operation and packaged dispatch together"
  2: "codex — build the independent packaged-command regression fixture"
tiers:
  1: "heavy — launcher removal must preserve files and links that belong to the user"
  2: "standard — extend the isolated XDG and launcher index regression fixture"
  3: "light — document the verified removal workflow and check the manual links"
reviewers:
  - "agy — review launcher ownership, precedence and both pinned upstream commands"
  - "claude — review the integrated diff and packaged regression"
files:
  - pkgs/omarchy/2096-launcher-aliases.sh
  - pkgs/omarchy/2096-app-library-aliases.patch
  - pkgs/omarchy/2113-webapp-remove.patch
  - pkgs/omarchy/default.nix
  - pkgs/omarchy/nix-bin/omarchy-refresh-applications
  - tests/provision-launchers.nix
  - docs/manual/configuration.md
  - pkgs/omarchy/skills/nixarchy/apps.md
  - plan/2026-12-04-2113-web-app-removal.md
dependencies: []
---

# Plan: Make bundled web apps removable

The core package installs the original stock launchers under canonical desktop
IDs. Remove a bundled entry for the current user with a desktop override under
the same ID. Use the existing XDG data-home and canonical naming helpers.
Preserve the user-local removal command and explicit bulk directory mode.
The exact upstream single, bulk and quick-launcher scripts are identical
on RC3 `68a637db` and Quattro `c82aef5e`.

## Steps

1. Extend `pkgs/omarchy/2096-launcher-aliases.sh` with the bundled web-app
   lookup and removal. Identify stock entries from the shipped applications
   directory and the existing web-app Exec forms. Accept exact raw basenames
   or canonical IDs. Create a complete `Hidden=true` desktop override with
   an ownership marker and no web-app Exec through exclusive creation in
   the user applications directory. Do not overwrite a regular file or symlink at that ID. Accept
   a repeat only for the exact override written by this command. Remove a
   regular legacy alias only when its bytes match the bundled launcher and
   the canonical override succeeded. Preserve edited copies and links.
   Update `omarchy-refresh-applications` to skip reseeding an alias when the
   canonical entry is the exact override. Leave #2096's ordinary alias
   visibility rule alone. Normalize XDG data-home precedence in the
   launcher scanner and Quick Launcher resolver, including fallback for
   a relative data-home value. The installed Remove Preinstalls command
   is a Nixarchy replacement and has its own existing local-only loop.

   Patch the shipped single and bulk commands through their package build
   in `pkgs/omarchy/default.nix`. Use the existing XDG data rules. Keep
   nested regular local web apps reachable by their previous names and
   preserve local-first lookup for user-created entries. A regular alias
   with the same bytes as stock takes the bundled route. List a bundled
   entry only once, under its canonical ID, when its user override is
   absent. A protected custom canonical entry is handled only as its
   actual user-owned launcher, if removable. Add a read-only predicate
   used by the menu's `when` so the picker is available for a stock-only
   account. A missing direct name reports absence and succeeds, which
   preserves the existing Xbox Cloud Gaming cleanup caller. Unrelated
   desktop files are preserved. On bulk
   without an explicit directory, apply the bundled removal as well as
   the existing regular local cleanup. An explicit directory scans only
   that directory. Keep local icon behavior for actual local web apps.
   Bundled removal changes desktop entries only. Refresh the desktop
   index through the existing update-desktop-database path. The Quick
   Launcher already passes the actual desktop basename to the shipped
   single command, so keep its dispatch. Update the explanation above
   its substitution in `pkgs/omarchy/default.nix`.
   Deps: both pinned upstream command bodies compared.
   Traps: never identify an app by display name alone; never dereference
   an existing link to authorize deletion; do not modify NixOS options.

2. Extend `tests/provision-launchers.nix` independently from the helper
   implementation. Use the shipped Quick Launcher command and CLI, a
   recorded deterministic picker and isolated XDG paths. A stock-only
   YouTube removal must remove the effective canonical row. Show that the
   same test fails on the baseline even when the CLI exits successfully.
   Vary an exact legacy alias, a custom web app and a same-display-name
   native app, an edited alias, and a Home Manager symlink at the canonical
   or raw ID. Check the isolation of a redirected XDG data home, a repeated
   removal, an explicitly supplied bulk directory, no-argument bulk, and
   refresh after removal. Assert that a stock-only account sees the Web
   App menu predicate, a single removal's marker survives bulk and repeat
   operations, and an absent direct name remains a successful no-op.
   Reuse the scanner's hidden and stock-alias records for visibility,
   then run the packaged fixture on RC3 and Quattro.
   Deps: test cases may be written from the spec before Step 1.
   Traps: test links with identical contents and distinguish command
   success from absence in the scanner.

3. Document Remove > Web App and direct removal in the configuration
   manual and the packaged apps skill. Explain that bundled web-app
   removal applies to the current user and persists across generation
   changes. Mention the effect on associated URL handling and the dock.
   The curated package selection still handles software.
   Check links, grep the installed help, and use the exact fixtures from
   Step 2 for the commands documented.
   Deps: 1 and 2.
   Traps: desktop entries and browser profiles are separate.

## Rollback

Revert the package changes and remove only the exact Nixarchy-written
desktop overrides the user wants to restore. Reinstall a previously
removed user-created web app through its existing install command.

## Tests

Run the packaged launcher and menu checks with the RC3 lock and the
exact Quattro candidate, then the generated suite and pinned lint.
Record red and green output with the PR.

## Deviations

The upstream installer also used a fixed default data location. Its launcher,
icon and icon-cache paths now use the same XDG data home as removal and the
launcher index. This keeps new user-installed launchers removable when the
user has redirected that directory.

Removal also looks in the distinct legacy data root when the user redirects
`XDG_DATA_HOME`. Direct, picker and default bulk paths can still remove old
local launchers and their icons. Bundled markers remain in the effective root.

The bin ledger records the packaged command changes in `data/bin-ledger.nix`.
The Microsoft service remover now checks both data roots, which preserves its
cleanup behavior after the installer started using the effective XDG root.
An exact legacy stock copy resolves to bundled removal in either root.

## Review triage

- agy plan: `timed_out`.
- Claude confirmed the exact scripts, ID mapping, Quick Launcher dispatch
  and refresh regression. It found root omissions in the stock-only menu
  condition and redirected XDG precedence. Both paths are in Step 1.
- A marker without a web-app Exec stays outside the local scans. The alias
  takes the bundled route and the picker reports each removable entry once.
- The shipped Remove Preinstalls command is the local-only replacement.
  The plan preserves successful absence for a direct cleanup name.
- The manual will explain the dock and URL association effects. Quickshell
  visibility remains covered through the shipped scanner contract.

- Claude diff review found missing bin ledger rows and two redirected XDG
  regressions. The ledger now classifies the patched commands and the fixture
  checks the legacy stock lookup and Microsoft cleanup. Removing an explicitly
  selected custom launcher can reveal the bundled entry. The manual now
  explains how to remove the revealed entry.
