---
status: draft
issue: 2377
intent: intent/2026-12-22-2377-clone-real-home.md
---

# Spec: nixarchy-clone copies a real home, and still keeps private keys out

The owner approved the intent on 2026-12-22 with its three recommendations: a
real key still refuses the launch, test keys count as keys, and `node_modules`
is left out.

## What was measured

On the owner's home, read-only, counts and names only:

| | today | with this design |
|---|---|---|
| files to copy | 4,067,249 | 1,441,384 |
| size | 229 GiB | 111 GiB |
| time to list them | 85 s | 19 s |
| files that mention a key | 705 (intent) | 601 |
| files that refuse the launch | the same 705 | 158 |

The scan of all 110 GiB took 289 s with 8 processes. "Today" is without the
owner's own exclude file. The two counts of files that mention a key come from
different file lists, so they are not a before and after.

A first version of the scan hung for half an hour. It followed links to device
files and opened named pipes, which wait for ever. Reading the owner's home
directly is new here, so this is a rule in the design, not a detail.

## Design

### 1. One scanner, and what counts as a key (O1)

A new helper, `pkgs/microvm-clone-scan.py`, replaces the `grep`. A file refuses
the launch when it holds one of these:

- a private-key header (the PEM, OpenSSH and PGP forms matched today), and in the
  1024 bytes after it, before any zero byte, a run of at least 40 base64
  characters that has a lower-case letter, an upper-case letter and a digit;
- `AGE-SECRET-KEY-`, an optional type, `1`, and at least 20 characters of key.

The rule does not ask what stands between header and key. JSON escapes, quotes,
line numbers and `+` signs from a diff therefore make no difference. A stricter
rule, "the key follows directly", found 38 fewer files. Those are mostly agent
transcripts, and the design does not assume they are harmless.

It opens regular files only, without following links and without waiting
(`O_NOFOLLOW`, `O_NONBLOCK`, then a check of the open file). It reads in
overlapping blocks, not through a memory map, because a file that shrinks while
mapped kills the reader. A worker that dies, a read error or a file it may not
open is a failure, and a failure refuses the launch.

### 2. Scan first, and again after (O3)

1. List what rsync would transfer (its dry run, which already measures the size).
2. Refuse if that is over the size limit, as today.
3. **New:** scan those files in the owner's home. A hit refuses here. Nothing
   has been copied, and the previous copy stays as it was.
4. Copy.
5. Scan what was copied, as today. This catches a key that was written while the
   copy ran. A hit deletes the file from the copy and refuses.

`clone-scan-ok` keeps its meaning: with it, steps 3 and 5 look only at what this
launch transfers. Without it, they look at everything.

A first launch reads the home twice. The scan runs in up to 8 processes where
today's `grep` is one, and the second read is mostly from memory. The live run
measures both; O3 fails if a first launch is slower than on `main`.

### 3. What a refusal says (O1, O3, O5)

- **Keys:** the count, the first 20 names, and the path of a file that lists all
  of them as lines for `clone-exclude`. Adding them all is always safe: it keeps
  those files out of the VM.
- **Unreadable paths:** rsync's own messages are collected instead of printed.
  The refusal names the top folders that hold them, with the lines to add. Most
  of the 552 errors here come from one folder, Waydroid's data.
- **Too big:** the ten largest folders two levels deep, not five top-level ones.
  `.local` alone says little when it holds 36 GiB.

### 4. What is left out by default (O2)

Added to `data/microvm-clone-exclude.txt`:

- **Browser and app caches**, only below `.config`, `.local/share` and `.var/app`:
  `Cache`, `Code Cache`, `GPUCache`, the shader caches, `CacheStorage`,
  `ScriptCache`, `Crashpad`, `component_crx_cache` and `OptGuideOnDeviceModel`.
  A project folder called `Cache` is still copied. Cookies, saved logins, local
  storage and IndexedDB are not on the list.
- **Package caches:** npm, Go modules, Cargo's registry, Yarn, pnpm, Bun, NuGet,
  Gradle and Maven.
- **`node_modules`**, with one exception, below.
- **Local AI models, Steam's games and Waydroid's data.** They can all be
  downloaded again, and they take 17 GiB here.

**The exception:** `node_modules` inside a hidden folder of the home is copied.
Editor extensions and tools installed with npm live there, and they stop working
without it, with no project in which to reinstall them.

### 5. `vm list` does not wait (O4)

A launch holds the VM's lifecycle lock while it copies, and `vm list` takes that
lock for each VM. `launch_gate` will release it after it has marked the new
launch and before it copies. The launch still holds the VM's runner lock and
directory lock, so `rm`, `set-template` and a second `run` refuse as they do
now. A relaunch of a built VM (`--prebuilt`) already copies without the
lifecycle lock.

## This does not make every home fit

The limit stays at 40 GiB. After the new defaults, about 90 GiB of this home is
left, and it is real data: mail, downloads, agent sessions, editors. The owner
leaves more out or raises the limit with `--clone-max-gib`. Raising the default
would fill a smaller disk without asking.

## Alternatives rejected

- **Leave key files out and start anyway:** decided in the intent.
- **Only count files that begin with a header:** finds 34 files here and misses
  every key inside JSON or a larger file.
- **Skip the second scan:** a key written during the copy would reach the VM.
- **Second scan only for files whose change time moved:** faster, but a write
  through a memory map can leave that time unchanged.
- **`ripgrep` instead of a helper:** it cannot look at the text after a match and
  judge it without a second tool, and it does not refuse on unreadable files.
- **Make `vm list` give up on a locked VM:** its fields would then be missing at
  random, and the desktop's VM panel reads them.

## Risks

- **A key the new rule misses and today's finds.** This is the main risk. It
  needs a key body with no run of 40 characters within 1024 bytes, such as a key
  wrapped at under 40 columns. Standard tools wrap at 64 or 70.
- **Keys no text scan sees:** encrypted archives, compressed files, a whole PEM
  encoded again as base64, UTF-16. Today's scan misses them too, and the manual
  will say so.
- **158 files is still many.** Most are documentation, test keys and transcripts.
  One paste of the list clears them.
- A tool that is left out by default may be missed in the VM. The manual lists
  what is not copied.

## Coexistence

No option or service changes. Existing `clone-exclude` files keep working, and
their lines still come before the built-in list.

## Verification

- **O1:** `microvm-template` (its `microvm-mutations.sh`): keys made during the
  test with `ssh-keygen`, `openssl`, `gpg` and `age-keygen`, each also inside
  JSON, in a diff, with line numbers, and across a block boundary, all refuse.
  Files that only mention a header, and a program that holds the header text,
  pass. Red first: today's `grep`, and a rule that needs the key directly after
  the header.
- **O2:** the same test asserts every new entry, and that cookies, logins, a
  project's `Cache` and an extension's `node_modules` are copied.
- **O3:** a key refuses with the copy folder unchanged. A key written between the
  two scans is caught by the second. A pipe, a device link and a socket in the
  home do not stop the scan. Red first: each scan removed on its own.
- **O4:** `vm list` and `vm list --json` answer within 2 seconds while a stubbed
  copy waits; `rm`, `set-template` and a second `run` still refuse. Red first:
  the lock released where it is today.
- **O5:** an unreadable folder and an unreadable file are both named, with the
  line to add.
- **On the owner's host, before merge:** a first and a second launch of the real
  home, timed against `main`, with `vm list` run during the copy.
