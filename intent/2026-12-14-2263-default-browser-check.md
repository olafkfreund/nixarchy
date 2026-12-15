---
status: approved
issue: 2263
author: x
---

# Intent: the default browser shows its ✓ whichever desktop id holds it

## Problem

In Setup > Defaults > Browser, the row for the current default browser gets no
`✓` on the reporter's machine (#2263). On p620, with Chrome chosen through the
menu, it does.

Each row's `checked` condition compares a name with the output of
`omarchy-default-browser`, called with no arguments. That reader asks
`omarchy-cmd-default-browser` for the desktop id that holds
`x-scheme-handler/http`, then maps known ids to names. nixarchy already patches
that mapping for nixpkgs' names: `chromium-browser.desktop` and
`zen-beta.desktop` (`data/bin-ledger.nix`, #1303). An id the mapping does not
know is printed raw, so it matches no row and no `✓` appears.

nixpkgs ships **two** desktop ids for three of the browsers:

| Browser | Legacy id (mapped) | Reverse-DNS id (not mapped) |
|---|---|---|
| Chrome | `google-chrome.desktop` | `com.google.Chrome.desktop` |
| Edge | `microsoft-edge.desktop` | `com.microsoft.Edge.desktop` |
| Brave | `brave-browser.desktop` | a secondary app id (`make-brave.nix`) |

A browser that makes itself the default, from its own settings or its first-run
prompt, can write the reverse-DNS id. Then the menu shows no `✓` for any row.
This is the likeliest cause, but it is **not confirmed**. The report does not
say which browser is the default, and a browser this table does not cover could
fail the same way.

## Proposed outcome

- **O1.** The current default browser's row shows its `✓` whichever of that
  browser's desktop ids holds the default.
- **O2.** A check covers every desktop id that each browser in the menu
  installs here. A browser package that gains or renames an id fails the check
  instead of silently losing the `✓`.
- **O3.** The reporter's own case is identified (which browser, which id)
  before the fix is called done, so the fix is known to cover it.

## Affected users and systems

- Anyone whose default browser was set by the browser itself rather than
  through the menu.
- `omarchy-default-browser`'s patch (the reader), on both pins, and its ledger
  row.

## Constraints

- The setter keeps writing the ids it writes now. Only the reader learns the
  extra ids.
- Upstream routing (AGENTS.md §11): the reverse-DNS ids may be just as
  unmapped on Arch, which would make this partly upstream's bug. We patch the
  reader already, so the fix lands here. Whether to report it upstream is the
  owner's call; nothing is filed there unprompted.

## Open questions

- O3 needs the reporter to say which browser is their default and what
  `omarchy-cmd-default-browser` prints. I would ask on #2263 now, so the answer
  arrives while the spec is written. May I post that question?
