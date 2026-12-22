---
status: draft
issue: 2377
author: olafkfreund
---

# Intent: nixarchy-clone is a clean test desktop with the owner's logins, and nothing else

This replaces the version approved earlier on 2026-12-22, which kept copying the
whole home and made that copy smaller. The owner then said what the clone is for:
"Just the password and auth and the same nixarchy applications running if needed
for testing. That is it."

## Problem

`nixarchy-clone` (#2369, #2373) copies the owner's whole home except for a list
of things to leave out. For a real home that is 229 GiB and 4 million files, and
111 GiB without its caches. Launches take half an hour, the key scan names
hundreds of files, and documents, source code and session history end up in a VM
that never needed them.

The clone is for testing and verifying nixarchy's configuration and code, and for
showing its services, such as Nixi, while logged in as the owner. That needs the
logins:

| | size |
|---|---|
| Chrome logins, saved passwords and settings, all four profiles | 54 MiB |
| login keyring, which unlocks them | 0.1 MiB |
| logins of GitHub, GitLab, Claude, Codex and agy | under 1 MiB |

That such a copy stays logged in is already shown: in a clone of the real home,
Chrome opened webmail with no sign-in (#2369). That run had the whole profile;
whether the 54 MiB is enough is not proven yet.

The keyring needs care. It holds 101 entries, of which the logins above need
about ten: Chrome's storage key, the GitHub accounts and agy. Copying it whole,
as today, hands the VM every other secret in it, and needs the owner's login
password inside the VM to open it.

## Scope

This is one extra kind of VM beside nixarchy's other microVMs. It replaces none of
them. "Whole-home copy" below means only how `nixarchy-clone` itself works today.

It is for the owner's own test machines, razer and p620. The code ships with
nixarchy, so it is switched off for everybody until a host turns it on.

## Proposed outcome

- **O1.** A clone starts as a clean nixarchy desktop with Omarchy's own default
  theme. It holds the owner's logins from a short, fixed list, and nothing else
  of the owner's home.
- **O2.** Chrome in the clone opens a site the owner is logged in to, without
  signing in, also when Chrome is running on the host during the launch.
- **O3.** `gh`, `glab`, Claude, Codex and agy each answer as the owner in the
  clone, without signing in. Using them there does not sign the host out.
- **O4.** Every plugin nixarchy ships is installed and switched on in the clone,
  including those that are optional or off by default on a normal machine. Nixi
  answers a question there.
- **O5.** A clone can run the nixarchy code of a checkout the owner names,
  uncommitted changes included, not only the installed version.
- **O6.** With the default list, preparing the copy takes under 10 seconds and
  it is under 200 MiB, on the owner's real home.
- **O7.** The VM gets only the keyring entries its logins need, and never the
  owner's login password.
- **O8.** Browsing history, open tabs, documents and AI session history are not
  in the clone, so a recording does not show them.
- **O9.** No private key reaches the VM, and nothing is written back to the
  owner's home. Both hold today.
- **O10.** The owner can add more by name, such as another Chrome profile or a
  cloud login. A name that is not known is refused.

- **O11.** Every other microVM template, permanent VM and existing VM works as
  before, and none of them receives a login from this change.
- **O12.** The clone can be created only on a host whose configuration turns it
  on. The owner's configuration does so on razer and p620. Elsewhere it is not
  offered, and asking for it by name says how to turn it on.

## Affected users and systems

- Anyone who uses `nixarchy-clone`. It was merged on 2026-12-22 and is in no
  release, so its behaviour can change without a migration.
- razer and p620, through one setting each in the owner's own configuration.
- Existing `nixarchy-clone` VMs have to be created again.
- `pkgs/microvm.nix`, `modules/microvm/templates/nixarchy-clone.nix`,
  `data/microvm-clone-exclude.txt`, the microVM checks and the manual.

## Constraints

- **Copy, never mount the live folders.** Read-only, Chrome does not run
  properly; writable, the clone changes the real profile; and two Chromes on one
  profile can corrupt it.
- Chrome keeps its password database locked while it runs, so the copy must work
  without opening it, and must notice a file that changed half-way.
- ssh and gpg signing stay forwarded from the host. Key files are not copied.
- Claude's settings file also lists the owner's projects. Only its login part
  goes in.
- Default and extra names come from one list in the repository. The owner picks
  names, not paths.

## Known limits, to be stated in the manual

- Some sites tie a login to the computer. Those will ask to sign in again.
- Some services replace a login each time it is used. Using the clone can then
  sign the host out, or the other way round. Claude and Codex may work this way.
  O3 rules it out for them, so they may need a login of their own for the clone.
- The clone shows who the owner is: the Chrome account, web page contents, and
  the name in `git` and `gh`.
- Programs installed for the whole host, such as 1Password, are not in it.

- A plugin that needs hardware or a service the VM lacks is on, but may have
  nothing to show: gliff machines, or VMs inside the VM.

## Decisions

The owner decided on 2026-12-22:

1. **Chrome:** the `Default` profile. Others by name. razer has no profile of that
   name: Chrome there last used `Profile 2`. So the profile is a setting per host,
   `Default` unless set.
2. **Command-line logins:** GitHub, GitLab, Claude, Codex and agy. AWS, Azure,
   Google Cloud, Kubernetes and Docker by name.
3. **Desktop:** clean, with Omarchy's theme and all of nixarchy's plugins on.
4. **Purpose:** mostly testing and showing nixarchy's own services, and verifying
   configuration and code, in a full test environment.
5. **Scope:** an extra VM next to the existing microVMs, never a replacement, on
   razer and p620 only.

## Open questions

1. **Remove `nixarchy-clone`'s whole-home copy?** Recommendation: yes, together with its exclude
   file and size limit. Keeping both means testing both.
2. **Nixi's companion** can connect to the owner's WhatsApp and to other
   machines. Recommendation: it is on in the clone, but without the owner's
   WhatsApp link and machine list, so a test cannot send a real message.
3. **Which Chrome profile on razer?** Recommendation: `Profile 2`, the one last
   used there.
