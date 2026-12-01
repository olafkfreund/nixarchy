---
status: draft
issue: 2024
spec: spec/2026-12-01-2024-readonly-shares.md
coders:
  1: codex # the refused-path rule, small and security-critical, with its test table
  2: coder # the guest slots module and the flake wiring: declarative, mechanical
  3: codex # the CLI: argument parsing, path checks, daemon launch: tricky shell
  4: coder # the permanent-machine module: options, mapping, overlay, owner drop-in
  5: coder # the checks: template check, mutations script, boot test
  6: coder # skills, manual, upgrade note: words
reviewers:
  - codex # plan review: every spec decision carried over, line references right
  - claude # diff review of steps 1 and 3 (Codex implemented them): a fresh Opus agent
  - codex # diff review of steps 2, 4, 5 and 6 (the coder implemented them)
files:
  - data/microvm-refused-shares.nix
  - lib/microvm-refused-shares.nix
  - modules/microvm/work-slots.nix
  - flake.nix
  - pkgs/microvm.nix
  - modules/services/microvm.nix
  - tests/microvm-refused-shares.nix
  - tests/microvm-mutations.sh
  - tests/microvm-template.nix
  - tests/microvm-boot.nix
  - pkgs/omarchy/skills/ai-mirror/SKILL.md
  - pkgs/omarchy/skills/microvm-sandbox/SKILL.md
  - docs/manual/sandboxes.md
  - plan/2026-12-01-2024-readonly-shares.md
dependencies: []
---

# Plan: host folders in a MicroVM, read-only by default

Covers #2024 (disposable) and #2025 (permanent). **Branch:**
`feat/2024-readonly-shares`, from `origin/main` at `0ca0e8ad`. Line numbers
below are on that tree.

**Commits:** one per step, citing it, for example
`feat: one refused-share rule for the CLI and the module (#2024, step 1)`.
The PR closes #2024 and #2025.

This plan is self-contained.

## Approved decisions, carried over

**From the intent (owner, 2026-12-01)**

1. **Existing permanent machines' shares turn read-only on upgrade.**
   `readOnly` defaults to `true`, and the docs carry an upgrade note.
2. **A disposable VM has four fixed slots,** `work0` to `work3`.
3. **The overlay's upper layer is tmpfs,** lost at shutdown.
4. **The whole of `$HOME` is refused,** even read-only.

**From the spec**

5. **Disposable slots are virtiofs.**
   - Each slot's socket is relative, `workN.sock`, opened in the VM's
     directory.
   - The guest mount point is `/mnt/.work/N`.
   - The slots are added **only** to disposable runners, at `flake.nix:1783`
     (`"microvm-${name}" = mkMicrovm [ ];`) and its `-tcg` twin at `:1784`.
     They are never added to `modules/microvm/guest.nix`, which permanent
     machines also use.
6. **The guest unit `nixarchy-work-mounts`** reads `/mnt/host/work`. Each
   line is `<slot> <guest-path> <ro|rw>`.
   - `ro` is an overlay: `lowerdir=/mnt/.work/N`, with the upper and work
     directories under `/run/nixarchy-work/N/`.
   - `rw` is a bind mount.
   - A bad line is logged and skipped. The unit never fails the boot.
7. **CLI `create <name> --share <host>:<guest>[:ro|:rw]`:**
   - repeatable, at most 4 times;
   - the host path may start with `~/`; it must exist and be a directory,
     and is resolved with `realpath`;
   - the guest path must be absolute, and not `/`, nor under `/nix`,
     `/mnt/host`, `/mnt/.work`, `/proc`, `/sys`, `/dev`, `/run` or `/etc`;
   - the mode defaults to `ro`;
   - a share on the refused list is refused (decision 11).
8. **Storage and launch:**
   - Shares are stored host-only in `<dir>/work`:
     `<slot>\t<host-realpath>\t<guest-path>\t<mode>`.
   - Before QEMU starts, `exec_vm` starts four user-run `virtiofsd`
     processes, one per slot, each with
     `--socket-path=workN.sock --sandbox=namespace` and `--readonly` unless
     the slot is `rw`.
   - A slot in use is shared from its host path. An unused slot is shared
     read-only from `<dir>/work-empty`.
   - The guest's view (no host paths) is written to `<dir>/share/work` with
     `rm -f` first (#1076).
   - `virtiofsd` is added to `runtimeInputs`.
9. **CLI surface:**
   - `list --json` adds `shares: [{guest, mode, host}]`. Fields are only
     ever added.
   - `usage()`'s `create` line gains `[--share host:guest[:ro|:rw]]`.
   - `create` refuses a name over 40 characters, to keep socket paths under
     100 bytes.
10. **Permanent machines:**
    - `shares.*.readOnly`, default `true`;
    - each share maps to `proto = "virtiofs"`, `readOnly`,
      `mountPoint = "/mnt/.share/${tag}"`;
    - the guest gets `fileSystems.${userMountPoint}`: an overlay for `ro`
      (upper layer under `/run/nixarchy-share/${tag}`), a bind mount for
      `rw`;
    - when a share's source is under the owner's home
      (`config.users.users.${owner}.home`), that machine gets a drop-in on
      `microvm-virtiofsd@<name>` with `User = owner` and `Group = kvm`, plus
      `microvm.virtiofsd.extraArgs = [ "--sandbox=namespace" ]`;
    - an assertion refuses any share on the refused list.
11. **One refused list,** in `data/microvm-refused-shares.nix`:

    ```nix
    { home = [ "" ".ssh" ".gnupg" ".config/op" ".password-store" ];
      absolute = [ "/run/agenix" "/etc/ssh" ]; }
    ```

    - A share is refused when its resolved source **is** an entry, **is
      inside** one, or **contains** one.
    - The home itself (`""`) is refused only as an exact match, so `~/src`
      is allowed.
    - The CLI gets the list interpolated in. The module uses the same
      function. One test table runs the same cases through both.
12. **Skills and docs:**
    - the ai-mirror skill's VM path points at `--share`;
    - a `microvm-sandbox` stub gets a "Sharing folders" section, which
      #2037 grows later;
    - `docs/manual/sandboxes.md` covers `--share`, the refused list and an
      upgrade note.

## Repo traps that apply

- **`pkgs/microvm.nix` is a `writeShellApplication` inside a Nix indented
  string:** `''${…}`, shellcheck, `set -euo pipefail`, and no `awk`.
- **#1076:** the guest must never write the VM's own directory. Only
  `share/` is guest-visible, and the slots' sockets and `work` live beside
  it, never in it. `share/work` is `rm -f`'d before it is written, like
  `share/hostname` (`pkgs/microvm.nix:350-353`).
- **#762:** `list --json` only gains fields. nixarchy.microvm reads it.
- **Check (h)** (`tests/microvm-template.nix:890-900`): nixarchy.microvm
  reads `nixarchy vm help` with three patterns. Adding `[--share …]` to the
  `create` line must not touch the `run --detach`, `vm console` or
  `set-template` lines.
- **`exec ./current/bin/microvm-run`** (`:355`) replaces the shell.
  virtiofsd must be started before that line, as background children. Each
  daemon exits on its own once QEMU disconnects, because virtiofsd serves
  one connection.
- **tmpfiles** (`modules/services/microvm.nix:225-253`): a permanent
  machine's directories use the `09-` file so upstream's `10-` rules do not
  win (#1549). Do not add new state directories there without that prefix.
- **`modules/services/microvm.nix:276`** (`inherit (m) shares;`) appends to
  guest.nix's own two shares (store, hostdir). Keep them: map the new
  shares and append.

## Steps

1. **The refused-share rule** (Codex).
   - **`data/microvm-refused-shares.nix`:** the list from decision 11.
   - **`lib/microvm-refused-shares.nix`:** `{ home }: path: bool`, which
     applies decision 11 to an absolute, normalised path. It is exposed as
     `self.lib.refusedShare` next to `self.lib.mkMicrovm` in `flake.nix`.
   - **`tests/microvm-refused-shares.nix`:** a table of
     `{ path; refused; }` cases, with `home = "/home/u"`:
     - `/home/u`, `/home/u/.ssh`, `/home/u/.ssh/id`, `/home`, `/`,
       `/run/agenix` and `/run` are all refused;
     - `/home/u/src`, `/home/u/.config/nvim` and `/srv/data` are allowed.

     It is exposed as `checks.<system>.microvm-refused-shares`. Step 3 runs
     the same table through the CLI rule.
   - **Check:** `nix build .#checks.x86_64-linux.microvm-refused-shares`.

2. **The disposable guest slots** (coder).
   - **`modules/microvm/work-slots.nix`:**
     - four entries appended to `microvm.shares`: `tag = "work${n}"`,
       `socket = "work${n}.sock"`, `source = "work${n}"` (unused by QEMU,
       required by the option), `mountPoint = "/mnt/.work/${n}"`,
       `proto = "virtiofs"`;
     - the `nixarchy-work-mounts` oneshot unit from decision 6, with
       `RequiresMountsFor = [ "/mnt/host" ]` (the pattern at
       `modules/microvm/guest.nix:96-115`), `WantedBy = multi-user.target`,
       and its script in plain shell using `mount -t overlay` and
       `mount --bind`.
   - **`flake.nix:1783-1784`:** `mkMicrovm [ ./modules/microvm/work-slots.nix ]`
     for both variants. The `-tcg` list keeps its existing module after it.
   - **Check:**
     - `nix build .#microvm-shell` builds;
     - `nix eval .#microvm-shell.passthru` (or the runner's
       `share/microvm/virtiofs/work0/socket`) shows `work0.sock`.

3. **The CLI** (Codex). In `pkgs/microvm.nix`:
   - **`create_vm`** (`:227`):
     - parse `--share` in the existing option loop;
     - validate per decision 7;
     - apply the refused rule (interpolated from step 1's list, as a shell
       `case` over the resolved path and its parents);
     - refuse names over 40 characters;
     - write `<dir>/work`.
   - **`exec_vm`** (`:338-356`): before `cd "$dir"`, run `mkdir -p` on
     `work-empty`, write `share/work`, and start the four `virtiofsd`
     processes in the background, per decision 8. Wait up to 5 seconds for
     each socket to appear before `exec`. If one does not appear, print
     virtiofsd's stderr and exit 1.
   - **`list_vms`** (`:188`): add `shares` to the `--json` object, built
     with `jq` from `<dir>/work`.
   - **`usage()`:** extend only the `create` line.
   - **`runtimeInputs`** (`:86`): add `virtiofsd`.
   - **Check:**
     - `nix build .#nixarchy-vm`, which runs shellcheck;
     - run step 1's table through the CLI rule with a small loop in
       `tests/microvm-mutations.sh`.

4. **The permanent-machine module** (coder). In
   `modules/services/microvm.nix`:
   - **`shares` submodule** (`:149-180`): add
     `readOnly = lib.mkOption { type = lib.types.bool; default = true; … }`.
   - **`:276`:** replace `inherit (m) shares;` with the mapping from
     decision 10, appended to guest.nix's shares. Add the guest
     `fileSystems` entries to the machine's `config`.
   - **The owner drop-in and `extraArgs`,** for machines with a share under
     the owner's home, from decision 10.
   - **An assertion** using `self.lib.refusedShare`, or a direct import of
     `lib/microvm-refused-shares.nix` if `self` is not in scope.
   - **Check:** evaluate a test machine with one share under the home and
     one outside it, in step 5's template check.

5. **The checks** (coder).
   - **`tests/microvm-mutations.sh`:** each case in the spec's unit-level
     list must be refused and leave no VM directory:
     - a fifth `--share`;
     - a missing host path, or one that is a file;
     - `~`, `~/.ssh` or `/home`;
     - a guest path of `/`, `/nix/x` or `/mnt/host`;
     - a name over 40 characters.

     Then `~/src:/work` must be accepted, default to `ro`, write the correct
     `<dir>/work`, and appear in `list --json`. Stub `virtiofsd` the way the
     script stubs `systemd-run`.
   - **`tests/microvm-template.nix`:**
     - every disposable runner has four virtiofs shares with relative
       sockets;
     - a permanent test machine has none;
     - a permanent machine with a share under the home gets the
       `User = owner` drop-in and `--sandbox=namespace`;
     - one outside the home does not;
     - check (h) still passes.
   - **`tests/microvm-boot.nix`:** add a share to `machines.sandbox`
     (`:79`): a host directory `/srv/share-src` holding a file `f`, mounted
     read-only at `/srv/share`. In `testScript` (`:116`):
     - in the guest, `f` is readable;
     - writing `f` and creating `g` both succeed;
     - after the machine stops, `/srv/share-src` on the host is
       byte-identical;
     - a second share with `readOnly = false` writes through.

     The disposable-slot boot path is covered by the template check, plus
     the live check below, because the boot test node has no `nixarchy vm`
     flow. The test records that deviation from the spec's verification list
     in its own comment.
   - **Check:**
     - `nix build .#checks.x86_64-linux.microvm-template`;
     - `nix build .#checks.x86_64-linux.microvm-boot`;
     - `bash tests/microvm-mutations.sh <built nixarchy-vm>`.

6. **Skills and docs** (coder).
   - **`pkgs/omarchy/skills/ai-mirror/SKILL.md:43`:** say to bring a
     project in with `nixarchy vm create <name> --share <worktree>:/work`
     (read-only, with writes kept in the guest), instead of copying into
     `/mnt/host`.
   - **`pkgs/omarchy/skills/microvm-sandbox/SKILL.md`,** a new stub with
     frontmatter `name: microvm-sandbox` and a one-line description, plus a
     "Sharing folders" section:
     - read-only by default;
     - four slots;
     - `:rw` only for a worktree you mean to change;
     - the refused list and why;
     - "a VM does not protect what you share".

     Install it exactly the way the ai-mirror skill is installed. Find that
     with `grep -rn "skills/ai-mirror" modules pkgs`.
   - **`docs/manual/sandboxes.md`:**
     - a "Sharing a folder" section after "What is inside" (`:124`), with
       the `--share` syntax, read-only by default, the overlay, and the
       refused list;
     - an "Upgrading: shares are now read-only" section after "Upgrading
       from before #1100" (`:297`), covering permanent `shares` and the
       `readOnly = false` opt-out.
   - **Check:** the docs build, if there is a docs check
     (`grep -n docs flake.nix`), and the skill appears in the built
     closure.

## Tests

- Each step's check, in order.
- `nix flake check --no-build` evaluates, apart from the unfree
  `superwhisper` failure already on `main`.
- **Live on p620,** with no `nixarchy-apply` and the new CLI from the
  branch's build:
  - `create t1 --share ~/src/<a repo>:/work`, then `run --detach t1`;
  - in the guest, edit a file in `/work` and run its build;
  - on the host, `git status` in that repo is clean;
  - `stop t1`, then `rm t1`.

## Rollback

Revert the step commits. Disposable VMs keep any `<dir>/work` file, which an
older CLI ignores. Permanent machines go back to read-write 9p shares, as
before.

## Review log

(Filled in after the Codex plan review.)
