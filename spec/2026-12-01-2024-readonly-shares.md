---
status: approved
issue: 2024
intent: intent/2026-12-01-2024-readonly-shares.md
---

# Spec: host folders in a MicroVM, read-only by default

Covers #2024 (disposable) and #2025 (permanent). Line numbers are on
`origin/main` at `0ca0e8ad`.

## Design

### 0. Facts the design rests on (checked on p620, 2026-12-01)

- **A 9p share can be read-only.** microvm.nix's QEMU runner passes
  `readonly=` on `-fsdev` (`lib/runners/qemu.nix:303`). virtiofs is a
  `vhost-user-fs` device whose daemon must already be listening when QEMU
  starts (`:298-300`).
- **The runner records each virtiofs share's socket path.** It does this in
  `share/microvm/virtiofs/<tag>/socket` (`lib/runner.nix:258-265`).
  microvm.nix's own `virtiofsd-run` bakes `--readonly` in at build time
  (`nixos-modules/microvm/virtiofsd/default.nix:64`).
- **virtiofsd 1.14 runs unprivileged.** It runs with `--sandbox=namespace`
  and `--readonly`, needs no root, and waits on its socket. Tested as the
  owner on p620.
- **Unix socket paths are capped at about 108 bytes.** A socket in a VM's
  directory (`~/.local/state/nixarchy/microvm/<name>/work0.sock`) is 78 bytes
  for a 19-character name. Sockets are opened with a relative path from the
  VM's directory, as `share` already is.
- **Disposable runners are built per template, at `flake.nix:1771-1799`**
  (`"microvm-${name}" = mkMicrovm [ ];`), apart from permanent machines.

### 1. Disposable VMs: four virtiofs slots, configured per VM at run time

**Guest side.** A new module, `modules/microvm/work-slots.nix`, is added
only to the disposable runners: `mkMicrovm [ ./modules/microvm/work-slots.nix ]`
at `flake.nix:1783`, and the same for `-tcg`.

- **Four virtiofs shares,** `work0` to `work3`:
  - `tag = "workN"`;
  - `socket = "workN.sock"`, relative and resolved in the VM's directory;
  - `mountPoint = "/mnt/.work/N"`;
  - `proto = "virtiofs"`.
- **A guest unit, `nixarchy-work-mounts`,** runs after the `/mnt/host` mount
  and before `multi-user.target`. It reads `/mnt/host/work`, one line per
  slot in use: `<slot> <guest-path> <ro|rw>`. For each line:
  - **`ro`:** an overlay at `<guest-path>`.
    - `lowerdir=/mnt/.work/N`;
    - `upperdir` and `workdir` under `/run/nixarchy-work/N/`, which is tmpfs
      (decision 3);
    - the guest can write, and its writes vanish at shutdown.
  - **`rw`:** a bind mount of `/mnt/.work/N` at `<guest-path>`.
  - An unused slot is never mounted anywhere visible.
  - Lines it cannot parse are logged and skipped. The unit never fails the
    boot.

**Host side, in the `nixarchy-vm` CLI (`pkgs/microvm.nix`).**

- **`create <name> --share <host>:<guest>[:ro|:rw]`,** repeatable, at most
  four times (decision 2). Each share is checked at create time:
  - **The host path** may start with `~/`, which is expanded. It must exist
    and be a directory. It is resolved with `realpath`.
  - **The guest path** must be absolute and must not be `/`, or under
    `/nix`, `/mnt/host`, `/mnt/.work`, `/proc`, `/sys`, `/dev`, `/run` or
    `/etc`.
  - **The mode** defaults to `ro`.
  - **The refused list** is checked against the resolved host path
    (section 3).
- **Shares are stored in `<dir>/work`,** which the guest cannot see:
  `<slot>\t<host-realpath>\t<guest-path>\t<mode>`.
- **`run`, and the prebuilt launch behind `run --detach`, start the
  daemons.** Before QEMU starts, `launch_vm` starts four `virtiofsd`
  processes as the user, one per slot. Each runs with
  `--socket-path=workN.sock --sandbox=namespace` and, unless the slot is
  `rw`, `--readonly`.
  - **A slot in use** gets `--shared-dir=<host path>`.
  - **An unused slot** gets `--shared-dir=<dir>/work-empty`, an empty
    directory, always read-only.
  - It writes the guest's view, slot, guest path and mode with no host
    paths, to `<dir>/share/work`, as it already writes `share/hostname`
    (#1076: `rm -f` first, never followed as a symlink).
  - The daemons are children of the launch, so they stop with the VM, and
    a detached VM's unit cgroup takes them down too.
  - `virtiofsd` joins `runtimeInputs`.
- **`list --json`** gains `shares: [{guest, mode, host}]`. Fields are only
  added (#762).
- **Help:** the `create` line in `usage()` gains `[--share host:guest[:ro|:rw]]`.
  nixarchy.microvm's feature patterns (check (h)) do not change.

### 2. Permanent machines: `readOnly`, virtiofs, served as the owner

In `modules/services/microvm.nix`:

- **`shares.*.readOnly`** is a bool, default `true` (decision 1).
- **The mapping** at `:276`, today `inherit (m) shares;`, becomes one
  microvm.nix share per entry:
  - `proto = "virtiofs"`;
  - `readOnly = s.readOnly`;
  - `tag = s.tag`;
  - `source = s.source`;
  - `mountPoint = "/mnt/.share/${s.tag}"`.
- **A read-only share gets the same guest overlay,** built statically,
  since the module knows each share at build time:
  - `fileSystems.${s.mountPoint}` is an overlay with
    `lowerdir=/mnt/.share/${tag}` and the upper layer under
    `/run/nixarchy-share/${tag}`;
  - a `rw` share is a bind mount of `/mnt/.share/${tag}` at `s.mountPoint`;
  - the guest sees the folder at the path the user wrote, as before.
- **Served as the owner.**
  - When any of a machine's shares has a `source` under the owner's home
    (`config.users.users.${owner}.home`), the machine's virtiofsd unit,
    `microvm-virtiofsd@<name>`, gets an instance drop-in with `User = owner`
    and `Group = kvm`.
  - That machine also gets `microvm.virtiofsd.extraArgs = [ "--sandbox=namespace" ]`.
  - The home is never `chmod`ed.
  - Machines with no share under the home keep microvm.nix's default.
  - The owner is the module's existing `user` (`:71-80`), which defaults to
    `programs.nixarchy.user`.
- **An assertion** refuses any share whose `source` is on the refused list
  (section 3).

### 3. One refused list

`data/microvm-refused-shares.nix` lists paths relative to the owner's home,
plus absolute paths:

```nix
{ home = [ "" ".ssh" ".gnupg" ".config/op" ".password-store" ]; absolute = [ "/run/agenix" "/etc/ssh" ]; }
```

`""` means the home itself, refused even read-only (decision 4).

- **The rule:** a share is refused when its resolved source **is** one of
  these paths, **or is inside one** (except the home itself, where only an
  exact match is refused, so `~/src` is allowed), **or contains one** (a
  share of `/home` contains every home).
- **The CLI** gets the list interpolated in at build time and applies the
  rule to the resolved host path.
- **The module** applies the same rule in its assertion.
- **One test table,** `tests/microvm-refused-shares.nix`, runs the same
  cases through both.

### 4. Skills and docs (the epic rule)

- **`pkgs/omarchy/skills/ai-mirror/SKILL.md`:** its VM path says
  `--share <worktree>:/work` (read-only) as the way to bring a project in,
  instead of copying into `/mnt/host`.
- **The `microvm-sandbox` skill:** if #2037 has not landed, this PR adds a
  stub, `pkgs/omarchy/skills/microvm-sandbox/SKILL.md`, with a "Sharing
  folders" section: read-only by default, the four slots, what is refused
  and why, `:rw` only for a worktree you mean to change. #2037 grows it
  later.
- **Docs:**
  - `docs/manual`'s MicroVM page gets the `--share` syntax and the refused
    list;
  - a release note says permanent shares are now read-only by default, and
    how to opt out.

## Alternatives rejected

| Alternative | Why not |
| --- | --- |
| 9p read-only slots for disposable VMs | No daemons, but `:rw` would need a writable 9p share of a host path with no `security_model`, which the intent's #1076 constraint forbids. A slot's protocol is also fixed per template, so read-only and read-write cannot both be 9p and virtiofs. |
| microvm.nix's `virtiofsd-run` for disposable VMs | It bakes `--readonly` in at build time, and the runner is shared per template. A read-only or read-write choice per VM needs its own daemons. |
| A per-VM runner build | It breaks one closure per template, and makes the first run of every VM a build. |
| Upper layer on a volume | Decision 3: tmpfs. It can be a later option. |
| Loosening `~` (`chmod o+x`, ACLs) so `microvm` can read it | The intent forbids it. It also widens access for every other user and service. |
| Run every permanent machine's virtiofsd as the owner | Only machines that share from the home need it. Others keep upstream's tested default. |
| Two refused lists, one in bash and one in Nix | They would drift. One Nix file, interpolated into both, with one test table. |

## Risks

- **QEMU fails to start if a slot's daemon is missing.** That is why all
  four always run, with unused slots on an empty read-only directory. Cost:
  four small processes per running VM.
- **User namespaces.** `--sandbox=namespace` needs unprivileged user
  namespaces, which NixOS enables by default. If they are off, `run` fails
  with virtiofsd's own error. The CLI checks for that and says so.
- **Existing permanent machines change in three ways at once:** 9p becomes
  virtiofs, read-write becomes read-only, and the mount moves to an overlay
  at the same path. A machine that writes through stops being able to. The
  release note, and a `readOnly = false` opt-out, cover it. p620's and
  razer's declared machines are checked before the deploy: today they
  declare none.
- **Overlay over virtiofs.** The guest kernel needs `overlay` and
  `virtiofs`. Both are in the standard NixOS kernel. A missing module fails
  that mount, logged, and the rest boots.
- **The refused list misses something.** It is data, one file, easy to
  extend. The skill says plainly that a VM does not protect what you share.
- **Socket path length.** 78 bytes for a 19-character name, against a cap of
  about 108. Names are not otherwise length-limited today, so `create`
  gains a check of 40 characters or fewer, which keeps a socket path under
  100 bytes.
- **Hosts:** p620 and razer through edge, the bump and the deploy. p510 is
  not touched without the owner's OK.

## Verification

- **Unit-level** (`tests/microvm-mutations.sh`, CLI stubs):
  - each of the following must be refused, and none may leave a VM
    directory:
    - a fifth `--share`;
    - a missing host path, or one that is a file;
    - `--share ~:/x`, `~/.ssh:/x` and `/home:/x`;
    - a guest path of `/`, `/nix/x` or `/mnt/host`;
    - a name over 40 characters;
  - `~/src:/work` is accepted, defaults to `ro`, and writes `<dir>/work`
    correctly;
  - `list --json` shows the share.
- **Refused-list table** (`tests/microvm-refused-shares.nix`): the same
  cases give the same verdict through the CLI rule and the module's
  assertion.
- **Template check** (`checks.microvm-template`):
  - every disposable runner has the four virtiofs slots, with relative
    sockets;
  - no permanent machine gets them;
  - a permanent machine with a share under the home gets the `User = owner`
    drop-in and `--sandbox=namespace`.
- **Boot test** (extend `tests/microvm-boot.nix`): boot a disposable runner
  with one read-only slot over a host directory holding `f`, as the owner.
  In the guest:
  - `f` is readable, and writing `f` and a new `g` succeeds;
  - after shutdown, the host directory is byte-identical;
  - a second slot marked `rw` writes through.
- **Live on p620,** with no `nixarchy-apply`:
  - `create t1 --share ~/src/<repo>:/work`, then `run`;
  - in the guest, edit a file and run the build;
  - on the host, `git status` stays clean;
  - `rm t1`.
- `nix build .#checks.x86_64-linux.microvm-template` and the boot test pass,
  and `nix flake check --no-build` evaluates, apart from the unfree
  `superwhisper` failure already on `main`.

## Amendment, 2026-12-01, after the Codex plan review

The plan review found that one decision here cannot work, and that four gaps
weaken the design. Each finding was checked against the code. The owner
chose the replacement for the first. The rest close holes without changing
the intent.

1. **Permanent machines use upstream's root-run virtiofsd** (the owner's
   decision). This replaces "served as the owner" in section 2, which cannot
   work:
   - microvm.nix's supervisor is hard-coded `user = "root"`
     (`nixos-modules/microvm/virtiofsd/default.nix:19-21`);
   - `microvm-virtiofsd@` runs in the VM directory
     (`nixos-modules/host/default.nix:248`), which is `0750 microvm:kvm`.

   Root reads a `0700` home without loosening it. `--readonly` enforces
   read-only, and no drop-in sets `User =` any more.
2. **The refused list also covers the VMs' own state roots.** A share is
   refused if it is, is inside, or contains:
   - for disposable VMs, the CLI's `$stateDir`;
   - for permanent machines, `microvm.stateDir`.

   Otherwise a writable share could expose `current`, `work` or `policy`.
   When the module's `user` is null, the home-relative entries apply to
   every normal user's home, and `/root` is refused.
3. **The rule is checked again at launch, against what is actually
   served.**
   - **Disposable:** `run` opens each host directory as a file descriptor,
     checks the descriptor's real path against the rule (and against the
     path stored at create), and passes the descriptor's
     `/proc/self/fd/N` path to virtiofsd. The directory that was checked is
     the one that is served.
   - **Permanent:** an `ExecStartPre` on `microvm-virtiofsd@<name>`
     resolves each source and applies the rule before the daemon starts.
4. **The disposable daemon lifecycle is defined.**
   - The daemons start in the VM directory and remove any stale sockets
     first. They never inherit the lock (fd 9).
   - The runner is run as a child rather than `exec`ed, so the shell can
     stop every daemon when the runner exits, fails to start, or is
     signalled. The lock is still held by the shell for the run's whole
     life.
   - A failed launch releases the lock, so an immediate retry works.
5. **One mount implementation for both kinds.**
   - Permanent guests get their share manifest as a file at build time.
     Disposable guests read theirs from `/mnt/host/work` at boot.
   - The same `nixarchy-work-mounts` unit mounts both. For each entry it:
     - checks that the lower is mounted;
     - creates the target, upper and work directories;
     - re-validates the entry (an absolute guest path from
       `[A-Za-z0-9._/-]`, no `..`, not protected);
     - mounts it, and on failure skips that entry, logging it, and carries
       on with the next.
6. **Inputs are bounded.**
   - A host path containing a tab or a newline is refused at create.
   - A permanent share's `tag` must match `[A-Za-z0-9_-]+`, be unique, and
     not be `ro-store`, `hostdir` or `work0`–`work3`.
   - A VM with no `work` file launches as before and lists `shares: []`.
7. **The disposable end-to-end boot test stays,** as section "Verification"
   requires.
   - A TCG runner built with a small test-only probe module boots under the
     user, with one `ro` and one `rw` slot.
   - The probe writes its results to `/mnt/host` and powers off.
   - It also checks that writing the raw `ro` lower directly fails.
