---
status: approved
issue: 2113
intent: intent/2026-12-04-2113-web-app-removal.md
---

# Spec: Remove bundled and user-installed web apps

## Design

Nixarchy installs bundled web-app launchers under canonical desktop IDs
such as `omarchy-YouTube.desktop`. They belong to the core Omarchy
package and have no entry in the curated app selection. Removing one for
the current user writes a `Hidden=true` desktop entry with the same ID
in that user's XDG applications directory. It takes effect on launcher
refresh and persists across `nixarchy apply` and later generations.
The packaged desktop entry remains available to other users. This uses
the Desktop Entry Specification's recognized Hidden key.

The quick-launcher's Remove App action, Remove > Web App picker and
`omarchy webapp remove` all use the same removal path. The menu makes the picker available when either kind of web app can be
removed. The picker lists eligible bundled and user-installed launchers.
Resolve local web apps by their existing launcher filenames, preserving
support for older nested launchers. Resolve bundled web apps only from
the shipped web-app entries, using the existing canonical ID mapping.
A direct name that is already absent reports that outcome without an
error, preserving existing cleanup callers. An unrelated desktop file
is left alone. Managed links
and edited local entries that conflict with a bundled removal remain
owned by the user. A user-installed app selected explicitly continues to
use its ordinary removal behavior.

The no-argument remove-all command handles both sets. An explicit
application directory keeps its local-only behavior. Use the same
absolute `XDG_DATA_HOME` rule as launcher refresh and the launcher
index. Preserve browser data and package selections. A hidden entry also stops
serving as a dock item or a desktop URL handler for that account. For built-in
removal, suppress the byte-identical regular legacy alias and keep
refresh from reseeding it. Refresh still preserves edited launchers and
Home Manager links. Clear or replace only files that the command owns.
Users can add the same site again through Install > Web App.

## Alternatives rejected

Registering each bundled launcher as a curated package would change
the system and standalone Home Manager package-selection contracts.
Editing the store or removing the core package would break shared
launchers and their desktop IDs. A launcher-specific filter would leave
the entry visible to other programs that read XDG desktop files.

## Risks

A lower-priority stock entry can be revealed if its user copy is simply
deleted. An older byte-identical alias can return on refresh, and an
unrelated native app can share the same display name. Bind removal to
the desktop ID and shipped bytes. Write the marker without replacing
an existing file or symlink.

## Verification

Exercise the packaged quick-launcher action, direct single and bulk
commands, and the interactive picker on RC3 and Quattro. The fixture
uses the shipped launcher index and refresh. Check stock-only removal,
a byte-identical legacy alias, an edited user launcher, a Home Manager
link, an unrelated same-name native app, redirected XDG data, and an
explicit bulk directory. Confirm idempotence and that a refresh never
recreates a removed stock alias. Show a fail-first packaged regression
for stock-only removal before restoring the fix.
