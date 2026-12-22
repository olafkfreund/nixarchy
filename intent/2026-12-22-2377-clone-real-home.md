---
status: approved
issue: 2377
author: olafkfreund
---

# Intent: nixarchy-clone copies a real home, and still keeps private keys out

## Problem

`nixarchy-clone` (#2369, #2373) starts a VM with a copy of the owner's home. It
was tested with a throwaway home. A real one ran into five problems:

1. **Keys are found where there are none.** The scan looks for a key's first
   line anywhere in a file. It named 705 files. Only 72 begin with that line,
   and many of those are test files inside packages. Most of the rest are
   programs, source code and agent transcripts that only mention it. Transcripts
   change all the time, so any later launch can be refused at random.
2. **Data that can be fetched again is copied.** Only `~/.cache` is left out as
   a cache. Caches inside browser and Electron profiles, Chrome's on-device
   model, `~/.npm`, `~/go/pkg/mod` and `node_modules` are all copied. The first
   copy measured 173 GiB against a limit of 40.
3. **The scan runs last.** One refused launch first copied 107 GiB and took 28
   minutes.
4. **`nixarchy vm list` hangs while a clone is copying.** It waits for each VM's
   lifecycle lock, and the launch holds that lock until the copy ends.
5. **One unreadable folder stops the launch** with only `rsync exit 23`. It does
   not say which folder, or that it can be left out.

The owner can work around these with a long `clone-exclude` file. That is not a
safe answer: the more false alarms there are, the easier it is to exclude a real
key's warning along with them.

## Proposed outcome

- **O1.** A file that only mentions a key's first line does not refuse a launch.
  A file that holds a private key still does, also when the key sits inside JSON
  or in the middle of a larger file.
- **O2.** Browser and app caches, on-device models and package caches are left
  out by default. Logins and settings are still copied.
- **O3.** A home with a private key is refused before any file is copied, and
  the refusal names the files. A key that appears while the copy runs still
  never reaches the VM.
- **O4.** `nixarchy vm list` answers within 2 seconds while a clone is copying.
- **O5.** When something in the home cannot be read, the refusal names it and
  says how to leave it out.

## Affected users and systems

- Anyone who starts a `nixarchy-clone` VM, by command or through the
  `nixarchy vm` MCP server. Agents may do this too (#2369, decision 6).
- `pkgs/microvm.nix` (copy, scan, lock, list), `data/microvm-clone-exclude.txt`,
  the microVM checks and the manual's clone page.
- `nixarchy vm list --json` is read by the desktop's VM panel (#762), so its
  fields may only grow.

## Constraints

- **A private key must never reach the VM.** When the scan cannot decide or
  cannot read a file, it refuses. That is today's rule, and it stays.
- The allowlists for `.ssh` and `.gnupg`, and the protected folders, do not
  change.
- The owner's home is only ever read.
- No key material is printed or logged: file names only.
- Existing `clone-exclude` files keep working.
- The scan of a large home must not make a launch slower than it is today.

## Open questions

1. **What should happen when a real key is found?** Today the launch is refused
   until the owner excludes the file. The alternative is to leave the file out
   of the copy, say so, and start. The VM is equally free of the key either way.
   Recommendation: **keep refusing.** Files that go missing are easy to overlook,
   and #2369's decision 8 chose refusal.
2. **Test keys inside packages and source code.** They are real keys in form, and
   nothing in the file tells them from the owner's own. Recommendation: **they
   refuse like any other key.** Most of them disappear with the package caches
   (O2), and the owner excludes the rest by name.
3. **Should `node_modules` be left out everywhere?** It is large and full of test
   keys, but a project in the VM then needs a fresh install before it runs.
   Recommendation: **leave it out,** and say so in the manual.
