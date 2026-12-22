---
status: approved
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
- Keyring entries live in the launch snapshot only, in a directory of their own and
  never among the VM's secrets, which every guest command gets in its environment.
  They end in Omarchy's own default keyring, which opens without a password.
- A private key in any form stops the launch, also inside a cloud login file.
- PR #2383, #2381 and nixos_config#3875 are closed without merging (done 2026-12-22).
- The guest is a stock nixarchy desktop with every shipped plugin enabled.
- `--checkout PATH` builds the guest from a directory.
- The whole-home copy and everything that served it is removed.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 clean desktop, listed logins only | seed manifest equals the table; live: stock theme, no planted text | pre-merge |
| O2 Chrome signed in while the host's Chrome runs | live on p620, owner's home | pre-merge |
| O3 five programs answer, host not signed out | live, then the same programs on the host | pre-merge |
| O4 every plugin on, Nixi answers | live: installed and enabled ids both equal the shipped catalogue | pre-merge |
| O5 a checkout with uncommitted changes | live: a marker changed between two runs | pre-merge |
| O6 under 10 s and 200 MiB | live: the seed's own timing and size | pre-merge |
| O7 only the listed keyring entries, no login password | live: entry count and labels | pre-merge |
| O8 no history, tabs, documents, AI sessions | the same manifest and planted text as O1 | pre-merge |
| O9 no private key, home unchanged | planted keys in four forms; live home check, see step 2 on GitLab | pre-merge |
| O10 more logins by name, unknown refused | ai-mirror unit tests | pre-merge |
| O11 other templates and VMs unchanged | microVM checks and mutation tests | pre-merge |
| O12 only where turned on | hidden and refused everywhere when off; razer with `Profile 2` | post-merge |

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
   - `--out DIR` must exist, be empty, not be a symlink, belong to the caller and have
     mode 0700. It writes `files/` (home-relative), `keyring.json` (label, attributes,
     secret) and `manifest` (the relative paths), all 0600. On any failure it empties
     DIR again.
   - Chrome's storage key is taken from the default keyring only.
   - Claude keeps the access token and the account part of `.claude.json`. Codex and
     GitLab lose the refresh token. GitLab: run `glab api user` on the host first, as
     its access token lasts two hours and only a use renews it; a failure prints one
     line. That use writes glab's own config on the host, as any use of glab does. It
     is the one host file a launch may change.
   - Cloud logins: a file with a private key in it is refused by name, not trimmed.
     Checked forms: PEM and age text, the same inside JSON strings, base64 that decodes
     to one, and kubeconfig `client-key-data` or a path to a key.
   - Output is names, sizes and seconds. Errors never quote file contents.
   → verify by `python3 -m unittest tests.test_seed` with a fixture home of dummy
   logins and a fake keyring reader: exact manifest, no refresh token anywhere in the
   output, a dummy project name in `.claude.json` absent, each key form refused,
   changed-file retry and refusal, unknown name, missing login, a non-empty, symlinked
   or group-readable `--out` refused, DIR empty after a failure half-way, no dummy
   value on stdout or stderr; the packaged program once with dummy input;
   `nix flake check`.
   Deps: 1
   Traps: stdlib only, plus PyGObject as for a11y. `tests/test_seed.py` asserts that no
   MCP tool and no `ai-mirror` subcommand reaches it. Both repositories are public.
   Skills: none
3. `flake.lock`: ai-mirror to step 2's merge. In `pkgs/microvm.nix`:
   - **Opt-in.** With `test-desktop.json` missing or off, the template is not listed
     (`:312`, and so not over MCP), and `create` (`:592`), `set-template` (`:1626`) and
     every launch of an existing clone refuse, naming the setting.
   - **One seed per launch.** `exec_vm` (`:954`) makes the snapshot (`:968`). Right after,
     and before any share daemon starts, it seeds into `.snapshots/<name>/<id>/clone/`
     (0700), runs the key scan over it, and serves exactly that directory as the
     `clone-home` share (`:897`, today `$PWD/home`). Both entry points, `--prebuilt`
     (`:1511`) and the detached unit (`:1530`), reach `exec_vm`, so neither seeds in
     `launch_gate` (`:1472`) any more and no lifecycle lock is held while copying. The
     snapshot's own cleanup removes it on failure, signal and stop; stale ones go as
     stale snapshots do today. A detached launch shows a seed failure to its caller.
   - **No old password.** A clone's snapshot leaves out a stored `KEYRING_PASSWORD` and
     prints one line (`pkgs/microvm-secrets.py:449`).
   - **Old clones.** A clone with a whole-home `home/` directory is refused with the
     command to create it again. Nothing is deleted.
   - Remove the rsync, its rule helpers (`:1074-1470` except the owner alias and token),
     `--clone-max-gib`, the profile pinning and `data/microvm-clone-exclude.txt`.
   → verify by `tests/microvm-mutations.sh`, `tests/microvm-secrets.py` and
   `tests/microvm_mcp.py:570` (now expects a refusal when off, the notice when on) with a
   stub seed: every opt-in path above; a planted key refused; the served directory is
   this launch's own after a same-name relaunch and a template change; an old clone
   refused; no seed left after stop, build failure, SIGTERM and a killed launcher;
   `vm list` answers during a slow seed.
   Deps: 2
   Traps: a clone is recognised by its launch record, and the token is written apart
   from it (`pkgs/microvm-agent-forwarding.py:460,541-556`). Keep and test both. Other
   templates must build the same runner as before.
   Skills: microvm-nix
4. `modules/microvm/templates/nixarchy-clone.nix`: drop the `home-manager.users`
   override and turn on every optional plugin's own switch. `modules/microvm/clone-home.nix`:
   mount `clone/files` as the overlay's lower layer; replace the `KEYRING_PASSWORD` unlock
   and the owner's profile on PATH with a unit that stores `clone/keyring.json`, before Chrome
   and autostart, with a time limit and a notification on failure; a unit that runs
   `omarchy plugin enable` for every plugin of the shipped catalogue; Nixi's companion on, without
   the WhatsApp link and machine list; Chrome from the shared store.
   → verify by `nix build .#checks.x86_64-linux.microvm-clone-home`, whose
   `tests/microvm-clone-home.nix:113` now requires the Home Manager user it rejected
   before and compares the plugins with the catalogue, a normally gated one included;
   and a boot with a dummy entry, read back with `secret-tool`, that is absent from the
   environment of `nixarchy vm exec` and a login shell.
   Deps: 3
   Traps: the keyring service must know Omarchy's keyring file, so restart it when it
   started first. Never write `shell.json` while the shell runs (`modules/AGENTS.md:69`).
   If the guest's Home Manager stops on a seeded file, copy the files in after it
   instead of below it, and record the deviation.
   Skills: microvm-nix
5. `pkgs/microvm.nix:592,722-772`: `create --checkout PATH` records the path; `run`
   builds the runner from it, never a prebuilt runner (`:737`) or the fallback
   revision (`:762`).
   → verify by a mutation test with a usable prebuilt runner present: a tracked marker
   changed between two runs reaches both builds, a checkout that does not build fails
   the launch, a missing path and another template are refused.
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
3. O12: on razer, with its own `Profile 2` and Chrome running on the host, webmail opens
   signed in in a clone. On a host without the setting the template is not listed.
4. Tell the owner to delete `~/.config/nixarchy/clone-exclude` and recreate `shadow`.

## Tests

Steps' own checks, plus `nix fmt -- --ci`, statix, deadnix, `microvm-template`,
`microvm-mcp`, `microvm-clone-home` and `options-system`.

## Rollback

Turn the setting off: the template is refused again. Revert the nixarchy pull request
to get the whole-home copy back; it can go without reverting ai-mirror's, which does
nothing unless called.

## Deviations

- 2: Chrome's `Sync Data` is not copied. It holds synced tabs and history, which O8 rules
  out. Step 4 turns Chrome's sync off in the guest, so they are not downloaded either.
- 2: `gcloud` is not offered. It has no login without its refresh token, and none is copied.
- 3: the logins are at `.snapshots/<name>/clone/`, not `<name>/<id>/clone/`: there is one
  snapshot per VM, removed and made again at each launch. The checks that protect `--share`
  stay, the hard-link one too (it was part of the copy step); the others were not. The host's Chrome, Claude, Codex and agy are kept
  from the garbage collector at `clone-programs` in the VM's directory.
- 4: no unit of our own enables the plugins: nixarchy's first-login hook already turns every
  installed one on, in about three minutes. Omarchy's keyring file is made before the session,
  so no keyring service has to be restarted. Claude, Codex and agy come from the host's store
  paths like Chrome: they are unfree, and the template has none. The default browser is set to
  Chrome. The option `sessionHyprlandConfig` had no user left and is removed.
- 4: the keyring entries are stored at the user manager's start, and host commands wait for
  that. A first `agy` ran before them and found no login. Waiting on the graphical session
  would never end, since that waits for the boot.
- 7: the live script's CLI has a copy program that writes dummies, so it never reads the
  owner's keyring.

## Evidence

- 1 red: `store the older of the two Chrome keys, open webmail` → stays at "Gmail" for 42 s, no inbox
- 1: `37 MiB of Chrome files and the default keyring's key, open webmail` → "Inbox" title, no sign-in
- 1: `claude -p` in a VM without a refresh token → READY, exit 0
- 1: `codex exec` in a VM without a refresh token → READY, exit 0
- 1 red: `glab api user` in the VM with an expired access token → "session has expired and cannot be renewed"
- 1: `glab api user` in the VM after a use on the host renewed it → exit 0
- 1: `glab api user` on the host afterwards → still signed in; Claude and Codex files unchanged

- 2 red: `python3 -m unittest tests.test_seed` before `seed.py` handled links, WAL and encoded keys → codex-diff r1
- 2: `python3 -m unittest tests.test_seed` in ai-mirror → 13 tests, OK
- 2: `ai-mirror-seed --out DIR` on the owner's home, Chrome open → 6 logins, 33.8 MiB, 1.3 s
- 3 red: `nixarchy-vm create old --template nixarchy-clone` with main's CLI, setting off → "Created 'old'"
- 3: `nixarchy-vm create new --template nixarchy-clone`, setting off → refused, names testDesktop.enable, exit 1
- 3: `nix build .#checks.x86_64-linux.microvm-mcp` → exit 0
- 3: `nix build .#checks.x86_64-linux.microvm-template` → exit 0
- 4 red: `nixarchy vm exec ow -- agy -p` straight after boot, without the wait → "authentication required", exit 1
- 4: `nixarchy vm exec ow -- agy -p` straight after boot, with the wait → READY, exit 0; boot 34 s
- 4: `nix build .#checks.x86_64-linux.microvm-clone-home` → exit 0
- 5: `nixarchy vm run co` twice from a checkout, an uncommitted marker changed between → "one", then "two"
- 6: `python3 tests/microvm-secrets.py CLI` with the pseudo-terminal case → passed
- O8: `History` and `Sync Data` in the VM's Chrome after 50 s of mail → 0 rows, an empty database
- 7 red: `codex exec` in the first VM with the owner's logins → "codex is not installed", exit 127
- 7: `bash tests/microvm-clone-home-live.sh kvm FIXTURE-CLI LIVE-RUNNER DESKTOP-RUNNER` → 50 PASS, exit 0
- O1: `find /mnt/.clone-lower/files` with the owner's logins → only the listed programs' files; the live run's dummies are the only text of the home
- O9: `bash tests/microvm-clone-home-live.sh …` → "the owner's home is unchanged"; planted keys: `tests.test_seed` in ai-mirror
- O2: `google-chrome-stable https://mail.google.com` in the VM, the host's Chrome open → "Inbox" title, no sign-in
- O3: `gh, glab, claude, codex, agy` in the VM, then on the host → all exit 0 or READY in both
- O4: `omarchy-plugin-list --json` against the installed plugins → 18 installed, none off; `nixi --ask` exit 0
- O5: `nixarchy vm run co` with the marker changed → the second launch shows the new value
- O6: `nixarchy vm run ow`, the seed's own line → 33.8 MiB in 1.4 to 1.9 s
- O7: `jq '.[].label' keyring.json` → 5 entries: Chrome's key, three of gh's, agy's; no login password
- O10: `python3 -m unittest tests.test_seed` in ai-mirror → 13 tests, OK
- O11: `nix build .#checks.x86_64-linux.options-system` → exit 0

## Review triage

- codex r1: 9 findings
- codex r1 F1 [blocker] keyring entries and an old password reach guest commands => fixed (plan steps 3, 4)
- codex r1 F2 [blocker] the served files are not bound to one launch => fixed (plan step 3)
- codex r1 F3 [blocker] the opt-in misses listing, set-template and relaunch => fixed (plan step 3)
- codex r1 F4 cloud files can hold keys the scan misses; GitLab renewal writes on the host => fixed (plan step 2)
- codex r1 F5 the plugin check can pass with plugins missing => fixed (plan step 4, O4)
- codex r1 F6 O1 and O8 compare with the wrong set => fixed (plan steps 2, 4, O1, O8)
- codex r1 F7 the checkout check can use a prebuilt runner => fixed (plan step 5)
- codex r1 F8 the `--out` rules contradict each other => fixed (plan step 2)
- codex r1 F9 razer's signed-in check and the closed items are missing => fixed (post-merge 3, decisions)
- codex-diff r1: 6 findings (step 2, ai-mirror#170)
- codex-diff r1 F1 [blocker] gcloud's refresh token is copied => fixed (gcloud removed)
- codex-diff r1 F2 [blocker] a link brings in another file => fixed (test added)
- codex-diff r1 F3 [blocker] base64 age keys pass => fixed (test added)
- codex-diff r1 F4 [blocker] kubeconfig keys in flow layout pass => fixed (test added)
- codex-diff r1 F5 [blocker] a SQLite write-ahead log is left behind => fixed (test added)
- codex-diff r1 F6 keys are looked for after parts are left out => fixed (test added)
- codex-diff r2: 5 findings (steps 3 to 7)
- codex-diff r2 F1 [blocker] the hint for an old password clears every secret => fixed (the text says so)
- codex-diff r2 F2 `run --prebuilt` starts a stale checkout runner => fixed (refused, with a mutation test)
- codex-diff r2 F3 the live plugin check misses one that was not installed => fixed (compared with the catalogue)
- codex-diff r2 F4 nothing checks that the keyring value stays out of environments => fixed (two live checks)
- codex-diff r2 F5 no evidence for step 7, O1 and O9 => fixed (the live run in Evidence)
- codex-bot r1: 1 finding (the pull request's bot)
- codex-bot r1 F1 a hard link in a share exposes a protected file => fixed (check restored for shares, tests/microvm-mutations.sh)
