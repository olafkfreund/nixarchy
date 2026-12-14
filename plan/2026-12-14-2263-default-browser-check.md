---
status: approved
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
- **Unknown ids: match the program.** The `*)` branch runs
  `pkgs/omarchy/default-browser-name.sh` as a store script, with the id as
  `$1`. The spec described a function spliced into the reader. A script run
  with an argument behaves the same, and it keeps bash out of a Nix string; its
  body is top-level code, not a function definition (Codex plan r1, F5). It finds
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
  O3 needs two things from them, recorded in Evidence:
  - the resolver's output;
  - the first `Exec=` line of that desktop file.

  If the resolver prints nothing, or the program maps to no row, the plan adds
  what is needed before the PR leaves draft, as the spec requires (Codex plan
  r1, F4).

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the default browser's row shows its ✓ whichever of its desktop ids holds the default | checks.menu-conditions: AppMan, reverse-DNS and legacy cases on both pins | pre-merge |
| O2 a check covers each browser's desktop ids, so a renamed id fails instead of losing the ✓ | checks.menu-conditions asserts each mapped vendor id is still in its nixpkgs package text, and each program-table row by a case; break proofs in Evidence | pre-merge |
| O3 the reporter's own case is identified and covered | the reporter's resolver output and that file's first Exec= line in Evidence, reproduced by a case | pre-merge |

## Steps

1. pkgs/omarchy/default-browser-name.sh, pkgs/omarchy/default.nix (~1570, beside the `zen-beta.desktop` loop), data/bin-ledger.nix (`omarchy-default-browser`): the reader.
   - **The script** is bash, top-level code on `$1`, with `set -u`. It reads the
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
   - **Fixtures run as installed.** `omarchy-cmd-default-browser` keeps an
     entry only when `command -v` resolves its first `Exec=` word (both pins,
     resolver line 32). So each case:
     - writes an executable at the exact path its `Exec=` names;
     - sets PATH for that case only (`PATH=$casepath:$stubbed`), so the
       existing missing-Firefox test after it is unaffected;
     - first asserts `omarchy-cmd-default-browser` prints the fixture's id,
       then tests the reader (Codex plan r1, F3).
   - **AppMan:** `firefox-appman.desktop`, with
     `Exec=$HOME/.local/bin/firefox %u` and an executable at that path. The
     reader prints `firefox`, and `setup.default.browser.firefox`'s `checked`
     succeeds. If the reporter's real id or `Exec=` line differs (O3), the
     fixture takes theirs.
   - **The four vendor ids,** each with `Exec=$HOME/bin/vendor-launcher %U`, a
     program the fallback table does not know. Only the id table can answer
     these, so removing an id turns its case red (Codex plan r1, F2):
     - `com.google.Chrome.desktop` prints `chrome`;
     - `com.microsoft.Edge.desktop` prints `edge`;
     - `com.brave.Browser.desktop` prints `brave`;
     - `com.brave.Origin.desktop` prints `brave-origin`.
   - **The program table,** one loop case per row: `x.desktop` with
     `Exec=$HOME/bin/<program>`. Each prints its name.
   - **Unknown:** `foo.desktop`, with `Exec=$HOME/bin/foo` executable. The
     reader prints `foo.desktop`, and **no** `setup.default.browser.*` row's
     `checked` succeeds.
   - **The ids against nixpkgs (O2, Codex plan r1, F1).** No CI layer builds
     these unfree browsers, so the check reads the package text in
     `pkgs.path`. Pass `nixpkgsSrc = pkgs.path` to the runCommand, and assert:
     - `com.google.Chrome.desktop` and `google-chrome.desktop` appear in
       `pkgs/by-name/go/google-chrome/package.nix`;
     - `com.microsoft.Edge.desktop` and `microsoft-edge.desktop` appear in
       `pkgs/by-name/mi/microsoft-edge/package.nix`;
     - `appIdStem = "com.brave.Browser"`, `fileStem = "brave-browser"`,
       `"com.brave.Origin"` and `"brave-origin"` appear in
       `pkgs/applications/networking/browsers/brave/default.nix`.

     A nixpkgs bump that renames an id fails here, naming the file. The
     limit, that this is text and not the built package, goes in
     `tests/AGENTS.md`.
   - **`tests/AGENTS.md`:** one paragraph in the menu-conditions section. Ids
     are matched by table, then by the desktop file's program; `flatpak run`
     and `env` launchers are not matched; no CI layer builds the unfree
     browsers to confirm their ids.
   → verify:
     - `nix build .#checks.x86_64-linux.menu-conditions` passes on main's
       pin and in an edge-pin scratch tree (§8);
     - break proofs (§1):
       - replace the `*)` fallback with the old `echo`: the AppMan case fails
         with `reader printed firefox-appman.desktop, expected firefox`;
       - drop the `com.google.Chrome.desktop` alternative: its case fails
         with `reader printed com.google.Chrome.desktop, expected chrome`;
       - point the nixpkgs assertion at a misspelt id: it fails naming
         `google-chrome/package.nix`;
       - restore with `git checkout HEAD --` (§5), and it passes;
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

- Step 1: `pkgs/omarchy/default.nix` is a callPackage file with no `pkgs` in
  scope, so the store script is built with `writeShellScript` taken as an
  argument, the same function the plan named as `pkgs.writeShellScript`.
- Step 2: nixpkgs writes Chrome's legacy file as `google-$appname.desktop`
  (with `appname = "chrome"`), so the text `google-chrome.desktop` is not in
  `google-chrome/package.nix`. The check asserts `google-$appname.desktop`.
- Step 2: the reporter's id is `userapp-Firefox-Y7Q5V3.desktop`, a GLib
  userapp entry (their comment on #2263), so the AppMan case uses that id in
  place of `firefox-appman.desktop`, as the plan allows.
- Step 1: the four reverse-DNS ids are matched in `default-browser-name.sh`,
  ahead of its Exec= lookup, not added to the reader's own case. The four
  extra `--replace-fail` lines took the omarchy install phase to 123401
  bytes on edge, over `checks.install-phase-budget`'s 123000. The reader
  still names those ids the same browsers, because its `*)` branch hands
  every id it does not know to the script.

## Evidence

- 1: 1bbc2cd3
- 1: `nix build .#omarchy` → exit 0; `grep -c 'com.google.Chrome.desktop\|nixarchy-default-browser-name'` on its omarchy-default-browser → 2
- 1: `shellcheck pkgs/omarchy/default-browser-name.sh` → clean
- 2: 1bbc2cd3
- 2: `nix build .#checks.x86_64-linux.menu-conditions` → exit 0, "ok the default browser is named by nixpkgs' ids and by its program"
- 2 red: `*)` back to `echo "$current_browser"` → exit 1, "FAILED reader printed userapp-Firefox-Y7Q5V3.desktop, expected firefox"
- 2 red: `com.google.Chrome.desktop` alternative dropped → exit 1, "FAILED reader printed com.google.Chrome.desktop, expected chrome (default com.google.Chrome.desktop)"
- 2 red: nixpkgs assertion misspelt → exit 1, "FAILED pkgs/by-name/go/google-chrome/package.nix no longer says com.google.Chrom.desktop"
- 2: this branch merged into origin/edge (cea081dc) `checks.menu-conditions` → exit 0
- 2: every generated check (232 targets) → exit 0; `session` alone → exit 0
- 2: 5009e460
- 2: `bash pkgs/omarchy/default-browser-name.sh ''` → exit 0, prints nothing
- 2 red: the fallback's guard back to `-r` only → exit 1, "FAILED the fallback exited non-zero for an empty id: … read: 0: read error: Is a directory"
- 2 red: a copy of nixpkgs' google-chrome/package.nix with `appname = "chrome"` renamed → exit 1, "no longer says appname=chrome"
- 2 red: a copy of nixpkgs' brave-origin package with `fileStem = "brave-origin"` renamed → exit 1, "no longer says fileStem = \"brave-origin\""
- 2: at 5009e460 on main's pin, `checks.menu-conditions` → exit 0; every generated check (232 targets) → exit 0; `session` → exit 0
- 1: b6680f1f
- 1 red: this branch merged into origin/edge 3b4e5d24 at 5009e460, `checks.install-phase-budget` → exit 1, "omarchy installPhase: 123401 bytes … FAIL: the install phase is over its budget"
- 1: at b6680f1f, `checks.install-phase-budget` → exit 0, 120761 bytes on main's pin; exit 0, 122833 bytes merged into edge (b190b490)
- 2 red: `com.google.Chrome.desktop` dropped from the fallback script → exit 1 (`checks.menu-conditions`)
- 2: at b6680f1f on main's pin, `checks.menu-conditions` → exit 0; every generated check (232 targets) → exit 0; `session` → exit 0
- 2: at b6680f1f merged into origin/edge 3b4e5d24 (b190b490), `checks.menu-conditions` → exit 0; every generated check (235 targets) → exit 0
- 2: `nix fmt -- --ci`, `statix check .`, `deadnix --fail .` → clean
- O1: `nix build .#checks.x86_64-linux.menu-conditions` → exit 0 on main's pin and on the edge merge
- O2: the misspelt-id and dropped-id break proofs above → exit 1 each
- O3: laishulu's resolver output on #2263 → "userapp-Firefox-Y7Q5V3.desktop"; the fixture uses that id. Pending: the file's `Exec=` line, asked of the reporter on #2263; until it is in the fixture, O3 is proven for the id only, and the PR stays draft

## Review triage

- codex r1: 5 findings
- codex r1 F1 [blocker] no check sees a package renaming a desktop id, and the per-row fallback cases are missing => fixed (step 2 asserts each mapped id in the nixpkgs package text, and loops over every program-table row)
- codex r1 F2 removing the Chrome id leaves its case green, because its Exec= also maps through the fallback => fixed (vendor-id fixtures run a program the table does not know)
- codex r1 F3 the resolver drops a fixture whose Exec= does not resolve, and a shared stub breaks the missing-Firefox test => fixed (executables at the exact path, per-case PATH, the resolver asserted first, the unknown case checks every row)
- codex r1 F4 the reporter's id alone cannot settle O3 => deferred: #2263 (the resolver output is recorded; the file's Exec= line is asked of the reporter, and the PR stays draft until the fixture runs it)
- codex r1 F5 a script holding only a function definition prints nothing => fixed (top-level script on $1; the change from the spec's spliced function is stated)
- codex-diff r1: 4 findings
- codex-diff r1 F1 O3 rests on the reporter's id alone; the Evidence O3 line overstated it => deferred: #2263 (the file's Exec= line is asked of the reporter; the O3 line now says pending, and the PR stays draft until the fixture runs it)
- codex-diff r1 F2 an empty id made the fallback read a directory and exit 1 => fixed (5009e460)
- codex-diff r1 F3 the rename checks stayed green when nixpkgs renamed Chrome's or Brave Origin's legacy file => fixed (5009e460)
- codex-diff r1 F4 the generated tier was recorded on one pin only => fixed (b6680f1f: tier on main's pin and on the edge merge, which found the install-phase budget overrun)
