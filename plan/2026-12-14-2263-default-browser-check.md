---
status: draft
issue: 2263
spec: spec/2026-12-14-2263-default-browser-check.md
tiers:
  1: "standard — new fallback logic in the reader on both pins; route-outcomes: no history; checked by step 2's cases"
  2: "light — about 25 lines in one existing check plus a docs paragraph"
reviewers:
  - codex (diff)   # agent-team default diff review; the manager implements, so Codex is the other provider
files:
  - plan/2026-12-14-2263-default-browser-check.md
  - pkgs/omarchy/default-browser-name.sh   # new: the Exec= fallback
  - pkgs/omarchy/default.nix               # the reader's substitutions
  - data/bin-ledger.nix                    # the reader's reason
  - tests/menu-conditions.sh               # new cases
  - tests/AGENTS.md                        # the stated limit
dependencies: []
---

# Plan: the default browser shows its ✓ whichever desktop id holds it

## Approved decisions, carried from the spec

- **How the ✓ works.** `omarchy-default-browser`, called with no arguments,
  maps the desktop id holding `x-scheme-handler/http` to a row name, and every
  `setup.default.browser.<x>` row's `checked` compares against it. Its `*)`
  branch prints the raw id, so any unknown id ticks nothing.
- **Known ids first.** The reader's table gains four reverse-DNS ids from the
  pinned nixpkgs:
  - `com.google.Chrome.desktop` → `chrome`
  - `com.microsoft.Edge.desktop` → `edge`
  - `com.brave.Browser.desktop` → `brave`
  - `com.brave.Origin.desktop` → `brave-origin`
- **Unknown ids: match the program.** The `*)` branch calls
  `pkgs/omarchy/default-browser-name.sh` (a store script). It finds
  `<id>` under `$XDG_DATA_HOME/applications`, then each `$XDG_DATA_DIRS` entry,
  in `omarchy-cmd-default-browser`'s order, with the same defaults. It takes
  the basename of the first word of the first `Exec=` line and maps it:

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

  Otherwise it prints the id unchanged, as today.
- **Out of scope:** the setter is unchanged. `flatpak run` and `env …`
  launchers are not matched, and `tests/AGENTS.md` says so.
- **The reporter's case** is AppMan Firefox, whose program is in
  `~/.local/bin` and whose desktop file is in `~/.local/share/applications`.
  The exact output is asked for on #2263; it goes into Evidence (O3).

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the default browser's row shows its ✓ whichever of its desktop ids holds the default | checks.menu-conditions: AppMan, reverse-DNS and legacy cases on both pins | pre-merge |
| O2 a check covers each browser's desktop ids, so a renamed id fails instead of losing the ✓ | break proofs of checks.menu-conditions in Evidence | pre-merge |
| O3 the reporter's own case is identified and covered | the reporter's omarchy-cmd-default-browser output in Evidence, matched by a case | pre-merge |

## Steps

1. pkgs/omarchy/default-browser-name.sh, pkgs/omarchy/default.nix (~1570, beside the `zen-beta.desktop` loop), data/bin-ledger.nix (`omarchy-default-browser`): the reader.
   - **The script** is bash: `name_of_id <id>`, with `set -u`. It reads the
     data dirs as `omarchy-cmd-default-browser` does:
     `${XDG_DATA_HOME:-$HOME/.local/share}:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}`.
     Then:
     - use the first readable `<dir>/applications/<id>`;
     - read the first `Exec=` line (strip `\r`);
     - `cmd=${exec%% *}; cmd=${cmd##*/}`;
     - map it through a `case` on the table above;
     - otherwise `printf '%s\n' "$1"`.
   - **In `default.nix`,** use one `substituteInPlace
     $out/share/omarchy/bin/omarchy-default-browser` with these
     `--replace-fail`s:
     - `'google-chrome.desktop) echo "chrome"'` →
       `'google-chrome.desktop | com.google.Chrome.desktop) echo "chrome"'`;
     - the same for `brave-browser.desktop) echo "brave"`,
       `brave-origin.desktop) echo "brave-origin"` and
       `microsoft-edge.desktop) echo "edge"`;
     - `'*) echo "$current_browser" ;;'` →
       `'*) ${pkgs.writeShellScript "nixarchy-default-browser-name" (builtins.readFile ./default-browser-name.sh)} "$current_browser" ;;'`.

     All five strings are on both pins (checked at v4.6.1 and quattro
     6d7e7ea). `--replace-fail` makes drift a build failure.
   - **The ledger:** add one sentence to the row's `reason`: unknown ids fall
     back to the desktop file's program (#2263).
   → verify:
     - `nix build .#omarchy` succeeds, on the package tier (§6 gates);
     - `grep -c 'com.google.Chrome.desktop\|nixarchy-default-browser-name'
       result/share/omarchy/bin/omarchy-default-browser` prints 2.
   Deps: none
   Traps:
   - a `''` string: `$current_browser` needs no escaping, `${` does (§5);
   - nixfmt after editing, and read `git diff --stat` (§5, the editor hook);
   - `writeShellApplication`'s shellcheck is not run on `writeShellScript`,
     so run `shellcheck` on the script by hand;
   - the shell reads the menu's `checked` with the session's env, so the
     script must not rely on anything beyond `$HOME` and the XDG variables.
   Skills: none

2. tests/menu-conditions.sh (after the Zen block, ~line 77), tests/AGENTS.md (menu-conditions section): cases and the limit.
   - **AppMan:** stub `firefox`, and write
     `$XDG_DATA_HOME/applications/firefox-appman.desktop` with
     `Exec=$HOME/.local/bin/firefox %u`. `xdg-get` answers
     `firefox-appman.desktop`. Assert that the reader prints `firefox` and
     that `setup.default.browser.firefox`'s `checked` succeeds.
   - **Reverse-DNS:** `com.google.Chrome.desktop` with
     `Exec=google-chrome-stable %U` and a stub. Assert the reader prints
     `chrome`.
   - **Unknown:** `foo.desktop` with `Exec=foo`. Assert the reader prints
     `foo.desktop`, and that the Firefox row is not checked.
   - Name each case in `ok` lines, as the file does.
   - **`tests/AGENTS.md`:** one paragraph in the menu-conditions section. Ids
     are matched by table, then by the desktop file's program; `flatpak run`
     and `env` launchers are not matched; no CI layer builds the unfree
     browsers to confirm their ids.
   → verify:
     - `nix build .#checks.x86_64-linux.menu-conditions` passes on main's
       pin and in an edge-pin scratch tree (§8);
     - break proofs (§1): replace the `*)` fallback with the old `echo`, and
       the AppMan case fails with `reader printed firefox-appman.desktop,
       expected firefox`; drop the Chrome alternative, and its case fails;
       restore with `git checkout HEAD --` (§5), and it passes;
     - the generated tier passes under both pins before the push (§6).
   Deps: 1
   Traps:
   - §1 prove the break landed (`git diff`);
   - bash, not zsh;
   - `git add` before evaluating (§5).
   Skills: none

## Post-merge

1. After edge publishes and p620 is redeployed, reply on #2263: thank
   laishulu, say what changed, and ask them to confirm the ✓ after their next
   update.

## Tests

- `nix build .#checks.x86_64-linux.menu-conditions` under both pins: pass.
- `shellcheck pkgs/omarchy/default-browser-name.sh`: clean.
- Every target `.github/scripts/generated-checks.sh` prints: pass.

## Rollback

Revert the PR. The reader prints unknown ids raw again, and no user state
changes.

## Deviations

None yet.

## Evidence

## Review triage
