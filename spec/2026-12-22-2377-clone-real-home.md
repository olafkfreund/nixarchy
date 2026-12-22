---
status: approved
issue: 2377
intent: intent/2026-12-22-2377-clone-real-home.md
---

# Spec: nixarchy-clone is a clean test desktop with the owner's logins

This also settles olafkfreund/nixos_config#3875 (the keyring password from agenix)
and PR #2383, which built it. See "What happens to the keyring password work".

## What was measured first (2026-12-22, p620)

A stock `nixarchy-desktop` VM got 37 MiB of Chrome files, copied in 0.1 s while
Chrome ran on the host, and one keyring entry. Chrome opened webmail at the inbox
with no sign-in. Three facts from that run shape the design:

- **No password is needed in the VM.** A clean nixarchy desktop has Omarchy's own
  default keyring, which is stored unencrypted and opens by itself.
- **The keyring service must start after that keyring's file exists.** In the test
  it had started earlier and prompted until it was restarted.
- **A host can hold two different "Chrome Safe Storage" entries.** Only the one in
  the default keyring worked; the older one in `login` left webmail not loading.

## Design

```
ai-mirror (host)                     nixarchy (host)                guest
setting: on, logins, profile   ->    create: refused when off
`ai-mirror-seed --out DIR`     ->    run: seed DIR, key scan   ->   files over a clean home
  files/   keyring.json              snapshot (never stored)   ->   entries into its own keyring
```

### Who owns what

- **ai-mirror** owns the setting, the list of logins and the copy step:
  `programs.ai-mirror.testDesktop.{enable, chromeProfile, extraLogins}` in its
  Home Manager module, and a command `ai-mirror-seed`. The setting is written to
  `~/.config/ai-mirror/test-desktop.json`.
- **nixarchy** owns the VM: the template, the runner, the key scan and the guest
  units. It calls the seed command of the ai-mirror it already has as an input,
  so there is no cycle and the two versions always match.
- **The owner's configuration** turns it on for razer (`Profile 2`) and p620.

The seed command is not an MCP tool and has no `ai-mirror` subcommand an agent is
pointed to. It is a separate program that only copies names from its fixed list.

### The logins

One table in ai-mirror. The owner names entries, never paths; an unknown name stops
the launch.

| Name | Files | Keyring entries | Default |
|---|---|---|---|
| `chrome` | `Local State` and eleven login files of one profile | the default keyring's Chrome storage key | yes |
| `github` | gh's `hosts.yml` and `config.yml` | gh's accounts | yes |
| `gitlab` | glab's `config.yml`, no refresh token | none | yes |
| `claude` | login part of two files, no refresh token, no MCP logins | none | yes |
| `codex` | `auth.json`, no refresh token | none | yes |
| `agy` | none | agy's one entry | yes |
| `aws`, `azure`, `gcloud`, `kube`, `docker` | their login files | none | by name |

- **Changing files.** Each file is copied with its journal and compared by time and
  size before and after, up to five times. A file that keeps changing stops the
  launch and is named. Nothing opens the databases.
- **A login that is missing** on the host prints one line and is skipped.
- **History.** History, sessions, tabs, bookmarks, extensions and IndexedDB are not
  in the table, so they cannot be copied.

### Not signing the host out (O3)

Claude, Codex and GitLab store a short-lived access token beside a refresh token. A
service that replaces the refresh token on use would sign out whoever used the old
one. The copy therefore **leaves the refresh token out**: the VM cannot renew
anything, so it cannot disturb the host. The price is that the login in a running VM
ends when its access token does. On the host tested, that was hours for Claude and
days for Codex. Stopping and starting the VM copies a fresh one.

Not yet proven: that each program accepts a file without its refresh token. That is
plan step 1. It uses the owner's live access tokens, so it needs the owner's OK, which
approving this spec gives. If a program refuses, it gets its own sign-in for the VM
through `nixarchy vm secret import`, and the spec is not changed for the others.

### The keyring

The seed step reads only the entries in the table. They go through the launch's
secrets snapshot, are removed with it, and are never written to the VM's stored
secrets or to the copied files. A guest unit waits for Omarchy's default keyring,
restarts the keyring service if it does not know that keyring, and stores the
entries. Chrome and the desktop's autostart wait for that unit, with a time limit. A
failure shows a notification in the VM.

### The clean desktop

- The template no longer empties `home-manager.users`, so the guest is a stock
  nixarchy desktop with Omarchy's theme. The copied files are placed over it before
  the session starts.
- All plugins nixarchy ships are enabled, including optional ones, from nixarchy's
  own plugin list, so a new plugin is on without an edit here. Nixi's companion is
  on, without the WhatsApp link and machine list.
- The host's Chrome is used from the shared store. Host-wide programs are not added.

### A checkout (O5)

`nixarchy vm create <name> --template nixarchy-clone --checkout PATH` builds the
guest from that directory, uncommitted changes to tracked files included, instead of
the pinned commit. The path is kept, and each `run` builds it again.

### Unchanged

Agent forwarding for ssh and gpg signing, the token gate, the private-key scan (now
over the small copy) and the tmpfs overlay stay as they are.

### What goes

The whole-home copy, `data/microvm-clone-exclude.txt`, the owner's
`clone-exclude`, `--clone-max-gib`, the owner's profile on PATH, and the guest's
`KEYRING_PASSWORD` unlock. The lifecycle lock is not held while seeding, so `vm list`
no longer waits. `nixarchy vm secret import --stdin` on a terminal gets a prompt that
does not echo, and Ctrl-C ends it without a traceback.

## What happens to the keyring password work

With this design no VM ever needs the owner's keyring password. PR #2383 and
nixos_config#3875 are closed without merging, and no password goes into agenix. Until
this ships, a clone is unlocked by a hand import as today.

## Alternatives rejected

- **Whole home plus the password from agenix (#2383).** It works and is tested, but
  gives the VM all keyring entries and the owner's password, against O7.
- **A VM keyring with a random password.** The password would have to sit next to
  the keyring in the same VM, so it protects nothing, and adds an unlock step.
- **All of it in ai-mirror.** ai-mirror would need nixarchy's VM runner: a cycle.
- **All of it in nixarchy.** Simplest, but the owner wants it as part of ai-mirror.
- **Copying refresh tokens.** Risks signing the host out.

## Risks

- The logins in the VM are real. Anything running there can act as the owner on
  those services while it runs. The manual says so.
- The VM's keyring is unencrypted. It lives in the VM's memory-backed home and goes
  when the VM stops.
- ai-mirror gains code that reads credentials. It is a separate program, off by
  default, with a fixed list, and prints names only.
- Chrome may change which files hold a login. The live check catches that.
- Some sites tie a login to one computer and will ask again.
- Existing `nixarchy-clone` VMs must be created again, `shadow` on p620 included.

## Verification

- O1, O8: list the guest home; every file from the host is in the table's list.
- O2: Chrome open on the host during launch; webmail reaches the inbox in the VM.
  Done once by hand (above); repeated with the built template on p620 and razer.
- O3: each of the five programs answers as the owner in the VM, and afterwards the
  host's login files still work. A test asserts no refresh token is in the copy.
- O4: the enabled list equals nixarchy's plugin list; Nixi answers a question.
- O5: an uncommitted marker in a checkout is visible in the guest.
- O6: timing and size on the owner's home: under 10 s and 200 MiB.
- O7: the guest's keyring entries equal the table's; no `KEYRING_PASSWORD`.
- O9: the planted-key test for the scan, and the unchanged-home check, both kept.
- O10: a test for an added name and for an unknown one.
- O11: the existing microVM checks and mutation tests pass.
- O12: `create` without the setting is refused and names the setting.
- Fixture tests use dummy logins only. No check prints a value.
