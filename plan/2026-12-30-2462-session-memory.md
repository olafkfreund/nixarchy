---
status: draft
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
  - tests/coexistence/fixtures.nix
  - tests/coexistence/default.nix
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

Measured in VMs with nixarchy's own session, 40 programs of 600 MB on 16 GB (details and all rounds: issue 2462):

| 16 GB, worst case | today | Omarchy's settings |
|---|---|---|
| Longest wait for an answer from Hyprland | 0.9 to 4.1 s | 0.1 to 1.0 s |
| Desktop memory swapped out | 426 to 503 MB | 0 |
| The kernel killed the Omarchy shell | 0 rounds | 5 of 16 rounds |

The last row is the catch. The shell runs in the same service as Hyprland, and systemd stops a service when the kernel
kills one of its processes (`OOMPolicy=stop`, the default). In 3 of 3 such rounds the whole desktop ended. With
`OOMPolicy=continue` it went on in 2 of 2 and the shell started again. Today's setup has the same weak spot; it only is
hit less often.

## Proposed outcome

- **O1.** When the kernel kills the shell for lack of memory, Hyprland and the open programs go on, and the shell comes back.
- **O2.** The desktop's memory is not swapped out, and 1 GB of it is protected; on machines up to 8 GB an eighth of the memory.
- **O3.** Every value is a default that the user's own configuration replaces without `mkForce`.

## Design

**The desktop service.** `OOMPolicy=continue` on both session types: `wayland-wm@` (uwsm) and `omarchy-hyprland`
(Omarchy's own, on edge). This comes first, because the other settings make a kill of the shell more likely.

**The three settings**, as Omarchy v4.6.3 has them:

- `session.slice` of the user: `MemorySwapMax=0`, `MemoryMin=1G`, `CPUWeight=500`.
- `user.slice`, `user-.slice` and `user@.service`: `MemoryMin=1G`. The kernel protects a group only as far as every
  group above it is protected.

**Small machines.** The amount of memory is not known when the configuration is built. A small service that only runs
with at most 9 GB (`ConditionMemory`) sets `MemoryMin=12.5%` on `user.slice` at boot. The groups below cannot get more
than that. Omarchy writes the same value into four files at install time.

**Rejected:**

- *The settings without the 1 GB floor:* at 16 GB the waits come back (up to 3.7 s).
- *`CPUWeight` alone:* no clear gain, and the desktop is swapped out as today.
- *Only `OOMPolicy=continue`:* safe, but the waits stay. It is the fallback if step 2 finds a problem.
- *The shell in a service of its own:* a larger change to Omarchy's session start.
- *Omarchy's larger zram and `swappiness=100` for up to 16 GB:* a change of its own, not measured here.

**Risks:** with memory completely full, the shell is killed more often than today and is gone for some seconds. The
longest wait seen in such a round was 15.6 s. This happens only when RAM and zram are both full. The numbers come from
VMs, not from a real machine.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the desktop survives a kill of the shell | `checks.session-memory`: the kernel kills the shell; same Hyprland process, a program still open, a new shell | pre-merge |
| O2 the desktop's memory is protected | `checks.session-memory` at 4 GB and 16 GB: the values in the kernel's cgroup files | pre-merge |
| O3 the user's values win | `checks.options-system` and a `coexistence` fixture | pre-merge |

## Steps

1. `modules/nixos.nix`, next to the `app.slice` rule (~2557) and the `wayland-wm@` service (~2441): the settings from
   the design, all `mkDefault`, only when `cfg.session` is on. `user.units."session.slice"` as a drop-in, as `app.slice`
   does it, so that systemd's own definition stays.
   → verify by `nix build .#checks.x86_64-linux.options-system` with a new assertion, and `coexistence` with a fixture
   that sets its own `MemoryMin`.
   Deps: none
   Traps: `omarchy-hyprland` only exists on edge, and a declared unit gets a `PATH` that hides Hyprland
   (`enableDefaultPath = false`, as for `wayland-wm@`). A changed desktop service must not restart on a switch.
   Skills: none
2. `tests/session-memory.nix`, registered like `gvfs-sleep` (`flake.nix`, `build.yml`, `generated-checks.sh`): a VM with
   nixarchy's session.
   - Read `memory.min`, `memory.swap.max` and `cpu.weight` of the four groups, at 4 GB and at 16 GB.
   - Open a program. Give the shell the highest `oom_score_adj` and let the kernel choose with SysRq `f`. Then: the
     journal names the shell as killed, Hyprland has the same process, the program runs, a new shell answers.
   → verify by `nix build .#checks.x86_64-linux.session-memory`. Red first: without `OOMPolicy=continue` the session
   ends.
   Deps: 1
   Traps: the test framework sets `vm.panic_on_oom=2`; set it to 0. Both session types need the case, stable and edge.
   Skills: none
3. `data/etc-overlay.nix`: the four memory rows from `divergent` to `native`, with the new values (they still say
   768 MB). `docs/internals/modules/nixos.md`: a section after `app.slice` with the reason and the numbers.
   `tests/AGENTS.md` and `docs/internals/tests/vm-boot.md`: the new check.
   → verify by `nix build .#checks.x86_64-linux.etc-overlay`.
   Deps: 1
   Traps: none
   Skills: none

## Post-merge

1. The next nixarchy bump in nixos_config brings it to p620, razer and p510. It takes effect at the next login.

## Tests

The checks of the steps, then the full `nix flake check` in CI.

## Rollback

Revert the commit. One host can take back a single value in its own configuration.

## Deviations

None yet.

## Evidence

## Review triage
