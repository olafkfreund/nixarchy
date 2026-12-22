---
status: draft
issue: 2377
author: olafkfreund
---

# Intent: nixarchy-clone carries the owner's logins, and nothing else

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

The clone is for testing, checking and showcases while logged in as the owner.
That needs the logins:

| | size |
|---|---|
| Chrome logins, saved passwords and settings, all four profiles | 54 MiB |
| login keyring, which unlocks them | 0.1 MiB |
| command-line logins (GitHub, GitLab and similar) | 0.4 MiB |

That such a copy stays logged in is already shown: in a clone of the real home,
Chrome opened webmail with no sign-in (#2369). That run had the whole profile;
whether the 54 MiB is enough is not proven yet.

## Proposed outcome

- **O1.** A clone starts as a clean nixarchy desktop that holds the owner's
  logins from a short, fixed list. Nothing outside the list is in the VM.
- **O2.** Chrome in the clone opens a site the owner is logged in to, without
  signing in, also when Chrome is running on the host during the launch.
- **O3.** With the default list, preparing the copy takes under 10 seconds and
  it is under 200 MiB, on the owner's real home.
- **O4.** The owner can add more by name (another Chrome profile, a cloud
  login, extensions), and a name that is not known is refused.
- **O5.** Programs the owner installed for their own user run in the clone.
- **O6.** Browsing history, open tabs and documents are not in the clone, so a
  recording does not show them.
- **O7.** No private key reaches the VM, and nothing is written back to the
  owner's home. Both hold today.

## Affected users and systems

- Anyone who uses `nixarchy-clone`. It was merged on 2026-12-22 and is in no
  release, so its behaviour can change without a migration.
- `pkgs/microvm.nix`, `modules/microvm/templates/nixarchy-clone.nix`,
  `data/microvm-clone-exclude.txt`, the microVM checks and the manual.

## Constraints

- **Copy, never mount the live folders.** Read-only, Chrome does not run
  properly; writable, the clone changes the real profile; and two Chromes on one
  profile can corrupt it.
- Chrome keeps its password database locked while it runs, so the copy must work
  without opening it, and must notice a file that changed half-way.
- ssh and gpg signing stay forwarded from the host. Key files are not copied.
- Default and extra names come from one list in the repository. The owner picks
  names, not paths.

## Known limits, to be stated in the manual

- Some sites tie a login to the computer. Those will ask to sign in again.
- Some services replace a login each time it is used. Using the clone can then
  sign the host out, or the other way round.
- The clone shows who the owner is: the Chrome account, web page contents, and
  the name in `git` and `gh`.
- Programs installed for the whole host, such as 1Password, are not in it.

## Decisions for the owner

1. **Which Chrome profile by default?** Recommendation: only `Default`, others by
   name. For showcases, a separate Chrome profile with test accounts is safest.
2. **Which command-line logins by default?** Recommendation: GitHub and GitLab.
   AWS, Azure, Google Cloud, Kubernetes, Docker and the AI tools by name, because
   agents can use this VM and its network is open.
3. **Whose desktop look?** Recommendation: the clean nixarchy look, with the
   owner's theme and keybindings available by name.
4. **Remove the whole-home copy?** Recommendation: yes, together with its exclude
   file and size limit. Keeping both means testing both.
