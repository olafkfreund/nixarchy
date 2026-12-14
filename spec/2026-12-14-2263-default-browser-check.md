---
status: approved
issue: 2263
intent: intent/2026-12-14-2263-default-browser-check.md
---

# Spec: the default browser shows its ✓ whichever desktop id holds it

## What the reporter's answer changed

The first draft added four known ids (Chrome, Edge and Brave's reverse-DNS
names). The reporter has since answered on #2263: their Firefox was installed
with **AppMan**, so its program is in `~/.local/bin` and its desktop file is in
`~/.local/share/applications`. AppMan's desktop file is not `firefox.desktop`,
so it is one more id the table does not know.

The same is true of Flatpak (`org.mozilla.firefox.desktop`), of an AppImage
integrator, and of any desktop file a user writes. A fixed table of ids cannot
cover installs that nixarchy does not make. The exact AppMan id is still to be
confirmed by the reporter's output (follow-up asked on #2263); the design does
not depend on it.

## Design

**When the id is unknown, the reader asks what the desktop file runs.**
`omarchy-default-browser`, called with no arguments, maps the desktop id
holding `x-scheme-handler/http` to a browser name, and every row's `checked`
compares against that name. Its `*)` branch prints the raw id today.
nixarchy's patch replaces that branch with a fallback that:

1. finds the desktop file in the XDG data dirs, in the order
   `omarchy-cmd-default-browser` searches them: `$XDG_DATA_HOME`, then
   `$XDG_DATA_DIRS`;
2. reads its first `Exec=` line and takes the basename of the first word, so
   `/home/u/.local/bin/firefox %u` becomes `firefox`;
3. maps that program to a row's name:

   | Program | Name |
   |---|---|
   | `firefox` | `firefox` |
   | `chromium`, `chromium-browser` | `chromium` |
   | `google-chrome`, `google-chrome-stable` | `chrome` |
   | `brave`, `brave-browser` | `brave` |
   | `brave-origin` | `brave-origin` |
   | `microsoft-edge`, `microsoft-edge-stable` | `edge` |
   | `zen`, `zen-beta`, `zen-browser` | `zen` |
   | `ladybird`, `Ladybird` | `ladybird` |

4. falls back to printing the raw id, as today, when nothing matches.

The fallback is a function in a new file, `pkgs/omarchy/default-browser-name.sh`,
spliced into the reader by `substituteInPlace --replace-fail` on the
`*) echo "$current_browser" ;;` line. That line is the same on both pins.

**The existing id table stays first,** with the four reverse-DNS ids added, so
nixpkgs' own installs never depend on parsing `Exec=`:

- `com.google.Chrome.desktop` → `chrome`
- `com.microsoft.Edge.desktop` → `edge`
- `com.brave.Browser.desktop` → `brave`
- `com.brave.Origin.desktop` → `brave-origin`

These come from the pinned nixpkgs: `google-chrome/package.nix:252-254`,
`microsoft-edge/package.nix:237-239`, and `brave/default.nix:7-17`.

The setter is unchanged, so a pick through the menu writes the same id as now.
Flatpak's `Exec=` is `flatpak run … org.mozilla.firefox`, whose first word is
`flatpak`, so it stays unmatched. That is a stated limit, not handled now (see
Risks).

**The check is `tests/menu-conditions.sh`,** extended beside the Zen block. In
its stub `$XDG_DATA_HOME/applications` it adds:

- `firefox-appman.desktop` with `Exec=$HOME/.local/bin/firefox %u` (a stub
  `firefox` on PATH): the reader prints `firefox`, and the Firefox row is
  checked;
- `com.google.Chrome.desktop`: the reader prints `chrome`;
- an unknown `foo.desktop` with `Exec=foo`: the reader prints `foo.desktop`
  unchanged, and no row is checked.

The ledger row for `omarchy-default-browser` gains a sentence. Its class stays
`patch`.

## Alternatives rejected

- **A fixed table of every id** (the first draft alone). It cannot know the
  names of installs nixarchy does not make, which is the reporter's case.
- **Match on the `Name=` field.** It is translated (`Name[zh_CN]=`) and
  free-form ("Firefox Web Browser", "Mozilla Firefox").
- **Rewrite the user's `mimeapps.list` to `firefox.desktop`.** That edits user
  state, and it would point at nixpkgs' Firefox, not the one they installed.
- **Make the setter write the AppMan id.** The setter does not know about the
  AppMan install, and the reporter may have set it from elsewhere.

## Risks

- **A wrong match.** A desktop file whose program is named `firefox` but is
  something else would tick the Firefox row. That is the same trust the
  launcher already places in `Exec=`.
- **Flatpak and wrapper launchers** (`flatpak run`, `env … firefox`) are not
  matched. Handling `env` takes one more word; `flatpak run`'s app id would
  need its own table. Both are left out until someone reports them, and
  `tests/AGENTS.md` says so.
- **Hand-written program table** (AGENTS.md §4: a hand list fails open). The
  check covers each row of the table with a stub, but a browser renaming its
  binary is caught only by the existing `zenBinary`-style assertions where
  they exist.
- **Hosts:** none. A script change in the tree.

## Verification

- O1: the new `menu-conditions` cases pass on main's pin and on edge's, and the
  existing legacy-id and Zen cases still pass.
- O2: break proofs (§1):
  - remove the fallback: the AppMan case fails with
    `reader printed firefox-appman.desktop, expected firefox`;
  - remove the Chrome id: its case fails;
  - restore both, and the check passes.
- O3: the reporter's `omarchy-cmd-default-browser` output, recorded in the
  plan's Evidence. If its desktop file's `Exec=` does not reduce to `firefox`,
  the plan adds what it needs before the PR leaves draft.
