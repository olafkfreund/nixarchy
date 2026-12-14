---
status: draft
issue: 2263
intent: intent/2026-12-14-2263-default-browser-check.md
---

# Spec: the default browser shows its ✓ whichever desktop id holds it

## Design

**The reader learns each browser's second desktop id.** `omarchy-default-browser`,
called with no arguments, maps the desktop id holding `x-scheme-handler/http` to
a browser name, and every row's `checked` compares against that name.
`pkgs/omarchy/default.nix` (about line 1561) already rewrites two of the
mapping's ids for nixpkgs. One more `substituteInPlace` extends four case
patterns, so each also accepts the id its nixpkgs package installs beside it:

| Name | Already mapped | Added |
|---|---|---|
| `chrome` | `google-chrome.desktop` | `com.google.Chrome.desktop` |
| `edge` | `microsoft-edge.desktop` | `com.microsoft.Edge.desktop` |
| `brave` | `brave-browser.desktop` | `com.brave.Browser.desktop` |
| `brave-origin` | `brave-origin.desktop` | `com.brave.Origin.desktop` |

The ids come from the pinned nixpkgs:

- `pkgs/by-name/go/google-chrome/package.nix:252-254`;
- `pkgs/by-name/mi/microsoft-edge/package.nix:237-239`;
- `pkgs/applications/networking/browsers/brave/default.nix:7-17` (`fileStem`,
  `appIdStem`).

Each rewrite matches the `<id>)` case label, as in
`google-chrome.desktop) echo "chrome"`. That pattern appears once, in the
reader; the setter's `desktop_id="…"` assignments do not end in `)` and stay as
they are. So a pick made through the menu still writes the legacy id. The
upstream text is the same on both pins (checked against v4.6.1 and quattro),
and `--replace-fail` turns any future drift into a build failure.

**The check is `tests/menu-conditions.sh`, extended the way the Zen block
already works.** For each of the four pairs, the check:

1. stubs `xdg-settings get` to answer the reverse-DNS id;
2. writes a desktop file under that id whose `Exec=` resolves, because the
   resolver reports only installed entries (quattro 1381fa0);
3. asserts the reader prints the name and the row's `checked` succeeds.

The ledger row for `omarchy-default-browser` gains a sentence naming the four
ids. Its class stays `patch`.

**O3** is evidence, not code. The reporter's answer on #2263 (which browser,
and what `omarchy-cmd-default-browser` prints) goes in the plan's Evidence. If
it names an id this table lacks, the plan adds it before the PR leaves draft.

## Alternatives rejected

- **Match on the desktop file's `Exec=` command rather than its id.** It needs
  no list, but `Exec=` is a nixpkgs wrapper path that differs per package and
  per version, and a new parser of `.desktop` files is more code to get wrong
  than four case labels.
- **Make the setter write the reverse-DNS id too.** It changes what the menu
  writes for every user to fix a reader. The reader is what fails.
- **Rewrite the user's `mimeapps.list` to the legacy id.** It edits user state
  behind the browser's back, and the browser would write its own id again.

## Risks

- **The table is hand-maintained (AGENTS.md §4: a hand list fails open).** A
  check that builds the browsers and lists their real desktop ids would close
  that, but Chrome, Edge and Brave are unfree vendor downloads, which CI does not
  fetch and the public cache must not hold. That hole is written into
  `tests/AGENTS.md` as a known limit (§3: say so when no layer can reach it). A
  rename in nixpkgs still fails loudly in one case: the reverse-DNS id string
  stops existing in the package expression. The plan's grep step catches that
  at the next bump, not CI.
- **`omarchy-remove-browser`** names desktop ids too. If it compares the current
  default against the legacy id, removing a browser that holds the reverse-DNS
  id would leave the default pointing at nothing. The plan checks that script,
  and a mismatch is fixed in the same change or filed.
- **Hosts:** none. The change is a string substitution in the tree.

## Verification

- O1: the four new `menu-conditions` cases pass, and the existing Zen and
  legacy-id cases still pass, on main's pin and on edge's.
- O2: break proof (§1). Drop one added id from the substitution: its case fails
  with `reader printed com.google.Chrome.desktop, expected chrome`. Restore it
  and the check passes.
- O3: the reporter's output, recorded in Evidence; the fix covers the id it
  names, or the plan adds it.
