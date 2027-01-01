---
status: proposed
issue: 2504
author: Ryan Mulligan
---

# Intent: Folio finds bsdtar (libarchive) at runtime for archive extraction and compression

## Problem

In upstream [omacom/folio](https://github.com/omacom/folio) (`src/fileops.cpp`, `runBsdtar()`), archive extraction, compression, and listing invoke `bsdtar` via `QProcess::start("bsdtar", args)`.

On Arch Linux, `libarchive` is part of the base system (required by `pacman`), so `bsdtar` is always available on `PATH`. On Nixarchy, `libarchive` is not installed by default and `pkgs/apps/folio.nix` does not wrap `libarchive` into Folio's `PATH`, unlike sibling Qt apps in `pkgs/apps/` (`monologue.nix`, `omacut.nix`, `signed.nix`, `hype.nix`, `omasnap.nix`). As a result, extracting or compressing an archive in Folio fails with:

- `Extracting needs bsdtar, from the libarchive package.`
- `Compressing needs bsdtar, from the libarchive package.`

## Proposed outcome

- **O1.** `pkgs/apps/folio.nix` wraps `libarchive` onto Folio's runtime `PATH` via `qtWrapperArgs`, so Folio's `bin/folio` wrapper resolves `bsdtar` without relying on ambient system packages.
- **O2.** `installCheckPhase` (or a package check) verifies that the wrapped `folio` runtime environment includes `bsdtar` (and/or archive extraction works via `bsdtar`).

## Affected users and systems

- `pkgs/apps/folio.nix` (packaged into `nixarchy-apps.folio` and Nixarchy's default file manager)
- Every Nixarchy desktop user extracting, compressing, or inspecting archives in Folio

## Constraints

- Mode A coexistence: untouched; wrapping `libarchive` inside `folio`'s Qt wrapper does not pollute the system profile or alter other packages.
- Preserve bundled plugins, the file chooser (`folio chooser`), and D-Bus activation (`FileManager1`).
- Follow the existing `qtWrapperArgs = [ "--prefix PATH : ${lib.makeBinPath [ ... ]}" ];` convention used by sibling apps in `pkgs/apps/`.

## Open questions

1. Should `pkgs/apps/folio.nix` also wrap `xdg-terminal-exec` (the only other `QProcess` command in `src/fileops.cpp`) or leave that to the desktop session `PATH`?
2. Should archive MIME types (`application/zip`, etc.) remain out of scope for this issue, or should a separate issue consider default archive opening behavior when third-party apps (e.g. `prismlauncher`) advertise `application/zip`?
