---
status: draft
issue: 2377
spec: spec/2026-12-22-2377-clone-real-home.md
tiers:
  1: "heavy — handles live logins"
  2: "heavy — reads credentials and the keyring"
  3: "heavy — replaces the copy step and moves secrets into the snapshot"
  4: "heavy — puts logins into the guest and orders them before the session"
  5: "standard — builds from a named directory, with a fixture test"
  6: "standard — terminal prompt for an existing command"
  7: "heavy — live check with real logins; proves the outcomes"
reviewers:
  - codex        # plan review (agent-team default)
  - codex (diff) # another provider than the implementer
files:
  - plan/2026-12-22-2377-clone-real-home.md
  - pkgs/microvm.nix
  - pkgs/microvm-secrets.py
  - pkgs/microvm-agent-forwarding.py
  - pkgs/omarchy/skills/microvm-sandbox/SKILL.md
  - modules/microvm/*.nix
  - modules/microvm/templates/*.nix
  - modules/nixos.nix
  - data/microvm-templates.nix
  - data/microvm-clone-exclude.txt
  - docs/manual/sandboxes.md
  - docs/internals/tests/boxes-and-plugins.md
  - tests/microvm*
  - tests/options.nix
  - flake.nix
  - flake.lock
dependencies:
  - flake.lock   # ai-mirror moves to the commit with ai-mirror-seed
---

# Plan: nixarchy-clone is a clean test desktop with the owner's logins

One extra VM template, off by default, for razer and p620. ai-mirror owns the
setting, the list of logins and the copy command. nixarchy owns the VM. Nothing else
of the owner's home enters it, and it never needs the owner's keyring password.

Decisions carried from the approved spec:

- `programs.ai-mirror.testDesktop.{enable, chromeProfile, extraLogins}` writes
  `~/.config/ai-mirror/test-desktop.json`. `ai-mirror-seed --out DIR` is a separate
  program, not an MCP tool.
- Names, never paths. Default: chrome, github, gitlab, claude, codex, agy. By name:
  aws, azure, gcloud, kube, docker. An unknown name stops the launch. A login missing
  on the host prints one line and is skipped.
- Files are copied with their journal and compared before and after, five tries.
- Refresh tokens and MCP logins are left out. The VM cannot renew a login; a new
  launch copies a fresh one.
- Keyring entries go through the launch snapshot only, into Omarchy's own default
  keyring in the guest, which opens without a password.
- The guest is a stock nixarchy desktop with every shipped plugin enabled.
- `--checkout PATH` builds the guest from a directory.
- The whole-home copy and everything that served it is removed.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 clean desktop, listed logins only | live: guest home file list equals the table | pre-merge |
| O2 Chrome signed in while the host's Chrome runs | live on p620, owner's home | pre-merge |
| O3 five programs answer, host not signed out | live, then the same programs on the host | pre-merge |
| O4 every plugin on, Nixi answers | live: enabled ids equal the installed ids | pre-merge |
| O5 a checkout with uncommitted changes | live: a marker file is in the guest | pre-merge |
| O6 under 10 s and 200 MiB | live: the seed's own timing and size | pre-merge |
| O7 only the listed keyring entries, no login password | live: entry count and labels | pre-merge |
| O8 no history, tabs, documents, AI sessions | the same file list as O1 | pre-merge |
| O9 no private key, home unchanged | fixture test with a planted key, live home check | pre-merge |
| O10 more logins by name, unknown refused | ai-mirror unit tests | pre-merge |
| O11 other templates and VMs unchanged | microVM checks and mutation tests | pre-merge |
| O12 only where turned on | `create` refused without the setting; razer after deploy | post-merge |

## Steps

1. Prove the access-only logins. Done before this plan, with the owner's approval of
   the spec: see Evidence.
   Deps: none
   Traps: never print a value; remove the test VM, which holds logins.
   Skills: none
2. ai-mirror repository, own issue, branch and pull request:
   `src/ai_mirror/seed.py` with the table of logins and `main`; `flake.nix:91-118`
   wraps it as `ai-mirror-seed`; `flake.nix:336` adds the `testDesktop` options and
   the JSON file; `docs/usage.md` and the code map in `AGENTS.md`.
   - `--out DIR` must be an empty directory of the caller with mode 0700. It writes
     `files/` (home-relative) and `keyring.json` (label, attributes, secret), all 0600.
   - Chrome's storage key is taken from the default keyring only.
   - Claude keeps the access token and the account part of `.claude.json`. Codex and
     GitLab lose the refresh token. GitLab: run `glab api user` on the host first, as
     its access token lasts two hours and only a use renews it; a failure prints one
     line.
   - Output is names, sizes and seconds. Errors never quote file contents.
   → verify by `python3 -m unittest tests.test_seed` with a fixture home of dummy
   logins and a fake keyring reader: exact file list, no refresh token anywhere in the
   output, changed-file retry and refusal, unknown name, missing login, an existing or
   open `--out` refused, no dummy value on stdout or stderr; `nix flake check`.
   Deps: 1
   Traps: stdlib only, plus PyGObject as for a11y. `tests/test_seed.py` asserts that no
   MCP tool and no `ai-mirror` subcommand reaches it. Both repositories are public.
   Skills: none
3. `flake.lock`: ai-mirror to step 2's merge. `pkgs/microvm.nix:592` (`create_vm`):
   refuse the template when `test-desktop.json` is missing or off, and name the
   setting. `pkgs/microvm.nix:1074-1470`: `clone_prepare` runs the seed into a new
   0700 directory, runs the existing key scan over `files/`, hands `keyring.json` to
   the launch snapshot and deletes it from the directory. Remove the rsync, its rule
   helpers, `--clone-max-gib`, the profile pinning and
   `data/microvm-clone-exclude.txt`. `pkgs/microvm.nix:1472,1524` (`launch_gate`,
   `detach_vm`): seed without holding the lifecycle lock.
   → verify by `tests/microvm-mutations.sh` and `tests/microvm-secrets.py` with a stub
   seed: refused when off, planted key refused, entries in the snapshot and not in the
   stored secrets or the served directory, all removed after stop, failure and
   SIGTERM, `vm list` answers during a slow seed.
   Deps: 2
   Traps: the forwarding helper reads the clone's launch record
   (`pkgs/microvm-agent-forwarding.py:541-556`); keep its token part. Other templates
   must build the same runner as before.
   Skills: microvm-nix
4. `modules/microvm/templates/nixarchy-clone.nix`: drop the `home-manager.users`
   override. `modules/microvm/clone-home.nix`: replace the `KEYRING_PASSWORD` unlock
   and the owner's profile on PATH with a unit that stores the entries, before Chrome
   and autostart, with a time limit and a notification on failure; a unit that runs
   `omarchy plugin enable` for every installed plugin; Nixi's companion on, without
   the WhatsApp link and machine list; Chrome from the shared store.
   → verify by `nix build .#checks.x86_64-linux.microvm-clone-home` and a sandboxed
   boot with a dummy keyring entry, read back with `secret-tool`.
   Deps: 3
   Traps: the keyring service must know Omarchy's keyring file, so restart it when it
   started first. Never write `shell.json` while the shell runs (`modules/AGENTS.md:69`).
   If the guest's Home Manager stops on a seeded file, copy the files in after it
   instead of below it, and record the deviation.
   Skills: microvm-nix
5. `pkgs/microvm.nix:592,722-772`: `create --checkout PATH` records the path; `run`
   builds the runner from it.
   → verify by a mutation test: a dirty tracked file reaches the build, a missing path
   and another template are refused.
   Deps: 3
   Traps: Nix ignores untracked files in a git checkout; print one line that says so.
   Skills: none
6. `pkgs/microvm-secrets.py` (`import --stdin`): on a terminal, prompt without echo;
   Ctrl-C exits 130 with one line.
   → verify by `tests/microvm-secrets.py` through a pseudo-terminal.
   Deps: none
   Traps: piped input stays byte-exact.
   Skills: none
7. `tests/microvm-clone-home-live.sh` for the new design with dummy logins, the manual
   and the skill text, then one run on p620 with the owner's logins for O1 to O8.
   → verify by the script's exit 0 and the O lines in Evidence.
   Deps: 4, 5, 6
   Traps: titles, names, counts and exit codes only, never values or mail. Remove the
   VM afterwards. Recreate `shadow` only when the owner agrees.
   Skills: none

## Post-merge

1. nixos_config: `testDesktop.enable` on p620 and razer, `chromeProfile = "Profile 2"`
   on razer. Its own small pull request.
2. After nixarchy reaches `edge`: `just p620`, then `just deploy-via-p620 razer`. Not
   p510.
3. O12: create and open a clone on razer; `create` on a host without the setting is
   refused.
4. Tell the owner to delete `~/.config/nixarchy/clone-exclude` and recreate `shadow`.

## Tests

Steps' own checks, plus `nix fmt -- --ci`, statix, deadnix, `microvm-template`,
`microvm-mcp`, `microvm-clone-home` and `options-system`.

## Rollback

Turn the setting off: the template is refused again. Revert the nixarchy pull request
to get the whole-home copy back; it can go without reverting ai-mirror's, which does
nothing unless called.

## Deviations

None yet.

## Evidence

- 1 red: `store the older of the two Chrome keys, open webmail` → stays at "Gmail" for 42 s, no inbox
- 1: `37 MiB of Chrome files and the default keyring's key, open webmail` → "Inbox" title, no sign-in
- 1: `claude -p` in a VM without a refresh token → READY, exit 0
- 1: `codex exec` in a VM without a refresh token → READY, exit 0
- 1 red: `glab api user` in the VM with an expired access token → "session has expired and cannot be renewed"
- 1: `glab api user` in the VM after a use on the host renewed it → exit 0
- 1: `glab api user` on the host afterwards → still signed in; Claude and Codex files unchanged

## Review triage

Waiting for codex r1.
