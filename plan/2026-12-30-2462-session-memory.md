---
status: approved
issue: 2462
tiers:
  1: "standard: unit settings with an evaluation check and a VM check"
  2: "standard: a new VM test that kills the shell on purpose"
  3: "light: notes and docs, no behaviour"
reviewers:
  - "codex (plan): agent-team plan review"
  - "codex (diff): agent-team diff review"
files:
  - plan/2026-12-30-2462-session-memory.md
  - modules/nixos.nix
  - data/etc-overlay.nix
  - tests/session-memory.nix
  - tests/options.nix
  - tests/etc-overlay.nix
  - tests/AGENTS.md
  - flake.nix
  - .github/workflows/build.yml
  - .github/scripts/generated-checks.sh
  - docs/internals/modules/nixos.md
  - docs/internals/tests/vm-boot.md
dependencies: []
---

# Plan: keep the desktop usable when memory runs out

## Why

When memory is full, the desktop itself is swapped out, and it stands still for seconds. Omarchy protects the desktop's
part (`session.slice`) with three settings. nixarchy does not have them.

Measured in VMs with nixarchy's own session, 40 programs of 600 MiB on 16 GB, five rounds each (all rounds: issue 2462):

| 16 GB, memory and zram full | today | Omarchy's settings | the same, with `OOMPolicy=continue` |
|---|---|---|---|
| Longest answer from Hyprland, shell alive | 0.9 to 4.1 s | 0.1 to 1.0 s | 0.1 to 1.4 s |
| Longest answer, shell killed | none | desktop gone | 2.5 and 15.6 s |
| Desktop memory swapped out | 426 to 503 MiB | 0 | 0 |
| Kernel killed the shell | 0 of 5 | 1 of 5 | 2 of 5 |
| Desktop gone | 0 of 5 | **1 of 5** | 0 of 5 |

The shell runs in the same service as Hyprland, and systemd stops a service when the kernel kills one of its processes
(`OOMPolicy=stop`, the default). Over all 16 rounds with Omarchy's settings the kernel killed the shell five times. The
desktop ended in 3 of 3 such rounds without `OOMPolicy=continue`, and went on in 2 of 2 with it. Today's setup has the
same weak spot, but no round hit it.

## Proposed outcome

- **O1.** When the kernel kills the shell for lack of memory, Hyprland and the open programs go on, and the shell comes back.
- **O2.** While the whole machine is short of memory, the desktop is not swapped out, and up to 1 GB of it, or an eighth
  of the memory if that is less, is kept from the kernel. Several desktops at once share that amount.
- **O3.** Every value is a default that the user's own configuration replaces without `mkForce`.

## Design

**The desktop service.** `OOMPolicy=continue` for both session types: `wayland-wm@` (uwsm) and `omarchy-hyprland`
(Omarchy's own, on edge). It comes first, because the other settings make a kill of the shell more likely. Both are
drop-in files `20-oom.conf` in one small package in `systemd.packages`. A drop-in for a service that does not exist does
nothing, so `main` can carry both, and edge needs no change of its own. A user's own value lands in `overrides.conf`,
which systemd reads later.

**The settings:**

- `session.slice` of the user, through `systemd.user.slices.session.sliceConfig`: `MemorySwapMax=0`, `MemoryMin=12.5%`,
  `CPUWeight=500`.
- `user.slice`, `user-.slice` and `user@.service`: `MemoryMin=1G`.

When the whole machine is short of memory, a group is protected only as far as the groups above it are. The desktop so
gets the smaller of the two: 512 MB on 4 GB, 1 GB on 8 GB and more. Omarchy reaches the same with four more files that
its installer writes on small machines. The difference: with 4 GB, the groups above keep a budget of 1 GB. Only
`session.slice` asks for protection, so nothing else can use it.

**Rejected:**

- *The settings without the 1 GB floor:* at 16 GB the waits come back (up to 3.7 s).
- *`CPUWeight` alone:* no clear gain, and the desktop is swapped out as today.
- *Only `OOMPolicy=continue`:* safe, but the waits stay. It is the fallback if step 2 finds a problem.
- *A service that sets the value at boot on small machines* (first draft): it would replace the user's own value.
- *`DefaultOOMPolicy=continue` for all user services:* too broad.
- *The shell in a service of its own:* a larger change to Omarchy's session start.
- *Omarchy's larger zram and `swappiness=100` for up to 16 GB:* a change of its own, not measured here.

**Risks:** with memory full, the kernel kills the shell more often than today, and it is gone for some seconds. All
numbers come from VMs, not from a real machine, and from few rounds.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the desktop survives a kill of the shell, on both session types | `checks.session-memory`, on `main` and on a scratch merge with `origin/edge` | pre-merge |
| O2 the desktop's memory is protected | `checks.session-memory` with 4 GB and with 16 GB | pre-merge |
| O3 the user's values win | `checks.session-memory` with a user's own values, `checks.options-system` | pre-merge |

## Steps

1. `modules/nixos.nix`, next to the `app.slice` rule (~2557): the settings from the design, each value `mkDefault`, only
   when `cfg.session` is on, and the package with the two drop-ins.
   → verify by `nix build .#checks.x86_64-linux.options-system` with assertions for every value and for a user's own
   `MemoryMin`, which must keep the other two settings.
   Deps: none
   Traps: a changed desktop service must not restart on a switch. systemd's own `session.slice` must stay and only be
   extended. A slice in the user manager is not in `systemd.slices`.
   Skills: none
2. `tests/session-memory.nix`, registered like `gvfs-sleep` (`flake.nix`, `build.yml`, `generated-checks.sh`): three VMs
   with nixarchy's session, side by side: 4 GB, 16 GB, and 4 GB with the user's own `MemoryMin=256M` and
   `OOMPolicy=stop`.
   - Take the path of the running Hyprland from `/proc/<pid>/cgroup`. On each level up to `user.slice`, read
     `memory.min`; on `session.slice` also `memory.swap.max` and `cpu.weight`. Compare with the memory the VM reports.
     `memory_recursiveprot` must be a mount option, or the protection does not reach the service.
   - Open a program. Give the shell the highest `oom_score_adj` and let the kernel choose with SysRq `f`. The kernel's
     message must name the shell's process, and that process must belong to the desktop's service. Then: the same
     Hyprland process, the program still open, and a new shell that answers.
   - With the user's `OOMPolicy=stop` the session must end. That proves both the override and the test itself.
   → verify by `nix build .#checks.x86_64-linux.session-memory`, once here and once in a scratch worktree with
   `origin/edge` merged, where the service must be `omarchy-hyprland`. Red first: without the drop-in the session ends.
   Deps: 1
   Traps: the test framework sets `vm.panic_on_oom=2`; set it to 0. A lost desktop answers quickly with an error, so
   count errors as failures.
   Skills: none
3. `data/etc-overlay.nix`: `session.slice`, `user.slice` and `user-.slice` become `native`, with the current values (the
   notes still say 768 MB). `user@.service` stays `divergent`: upstream also orders it after a service that nixarchy does
   not have. `docs/internals/modules/nixos.md`: a section after `app.slice` with the reason and the numbers.
   `tests/AGENTS.md` and `docs/internals/tests/vm-boot.md`: the new check.
   → verify by `nix build .#checks.x86_64-linux.etc-overlay`, which now also compares the memory values of these rows with
   upstream's files, so that a change upstream is noticed. Read the docs once more by hand.
   Deps: 1
   Traps: `session.slice` differs from upstream on purpose (12.5% for 1G); the comparison names that one exception.
   Skills: none

## Post-merge

1. The next nixarchy bump in nixos_config brings it to p620, razer and p510. It takes effect at the next login.

## Tests

The checks of the steps, then the full `nix flake check` in CI.

## Rollback

Revert the commit. One host can take back a single value in its own configuration.

## Deviations

- The Design says that nothing else can use the upper 1 GB. That is wrong: the kernel shares out what the desktop does
  not claim, to the user's other programs too. The values stay. On 4 GB, 1G on every level (the stricter case) had the
  shortest waits, 0.07 to 0.14 s, and 5 of 10 programs were killed, as today. `nixos.md` says it correctly.
- The Design says that edge needs no change of its own. It needs one: edge already has a `systemd.packages` list, and
  the merge has to join the two.
- Step 2: the test waits for the hook of the first login, which restarts the shell once and would pass for a recovery.

## Evidence

- 1: 3291831d
- 1: `nix build .#checks.x86_64-linux.options-system` → passes
- 2: 4dc9981d
- 2: `nix build .#checks.x86_64-linux.session-memory` → passes on main and on a merge with edge 0a453aea
- 2 red: `the same test with OOMPolicy=stop in the package` → "a new shell" never comes, the desktop is gone
- 3: `nix build .#checks.x86_64-linux.etc-overlay` → 111 files classified, the four memory files have the noted values
- O1: `nix build .#checks.x86_64-linux.session-memory` → same Hyprland, same program, a new shell that answers
- O2: `nix build .#checks.x86_64-linux.session-memory` → `memory.min` and `memory.swap.max` as designed on 4 and 16 GB
- O3: `nix build .#checks.x86_64-linux.session-memory` → 256M and OOMPolicy=stop of the user win

## Review triage

- codex-plan r1: 5 findings
- codex-plan r1 F1 [blocker] the boot service would replace the user's own value => fixed (plan/2026-12-30-2462-session-memory.md)
- codex-plan r1 F2 [blocker] O2 promised more than the kernel does => fixed (plan/2026-12-30-2462-session-memory.md)
- codex-plan r1 F3 no way to test both session types before the merge => fixed (plan/2026-12-30-2462-session-memory.md)
- codex-plan r1 F4 the table mixed two kinds of rounds => fixed (plan/2026-12-30-2462-session-memory.md)
- codex-plan r1 F5 user@.service is adopted only in part, and no check compared the values => fixed (plan/2026-12-30-2462-session-memory.md)
- codex-diff r1: 2 findings
- codex-diff r1 F1 programs can use the rest of the upper 1 GB, against the Design => fixed (docs/internals/modules/nixos.md)
- codex-diff r1 F2 the test did not ask the new shell for an answer => fixed (tests/session-memory.nix)
