# Setting up, and running VMs and MicroVMs

## The machine

- **Nix with flakes**, on NixOS or any Linux. Most checks build on x86_64-linux; aarch64 is
  evaluation-gated (`checks.aarch64-eval`).
- **KVM** for VM checks: `/dev/kvm` must exist and be writable by you (on NixOS, the `kvm`
  group). Without it QEMU falls back to TCG emulation, which is many times slower and has its
  own intermittent hangs (#2193).
- **Disk**: tens of GB free on the store's filesystem for VM checks; an install check builds a
  full system closure.
- **RAM**: 16 GB runs cheap checks and one VM check comfortably; each `options-*` shard
  evaluates the whole module surface and wants several GB on its own.

## First steps

```bash
git clone https://github.com/olafkfreund/nixarchy
cd nixarchy
nix develop          # nixd, statix, deadnix, qemu, gh; or `direnv allow`
nix run .#review     # what is stale right now, the same report as the nightly issue
```

`docs/internals/onboarding.md` is the half-hour orientation; read it once.

## Worktrees

One task, one worktree, one branch:

```bash
git worktree add -b fix/123-thing ../wt-123 origin/main
```

- Never share a worktree with another process, including an agent running in the background:
  two checkouts in one tree have rebased the wrong branch here (§5 (Git and flake mechanics that bite)).
- For a throwaway tree (a break proof, the other Omarchy pin), use
  `git worktree add --detach`; a `cp -a` of a worktree shares its index.
- Keep VM images and worktrees on a real disk. `/tmp` is often a RAM-backed tmpfs, and a VM
  image there competes with the machine's memory.
- Remove a worktree when its pull request merges: `git worktree remove ../wt-123`.

## Booting things

```bash
nix run .#vm                                            # the desktop in a VM
nix build .#checks.x86_64-linux.microvm-boot -L         # a MicroVM guest boots
nix build .#checks.x86_64-linux.microvm-work-slots -L   # MicroVM shares, secrets and slots
```

- **Where each VM check runs** is the "where" column of `tests/AGENTS.md`; `session` is marked
  CI only there. The others (`coexist`, `integration`, `plugin`) take 10-20 minutes each with KVM.
  Run one at a time unless your machine is large; a guest-side timeout is a hidden
  concurrency limit, and starving it looks like someone else's bug (§6 (How to run the checks, and what each one costs)).
- **MicroVM checks** (`microvm-*`) boot guests, inside a test VM or, like `microvm-work-slots`,
  straight from the build sandbox. Under TCG, as on CI's
  `-tcg` runner, `microvm-dev-twin-boot` takes about an hour; that is normal.
  `tests/AGENTS.md` says which runner each one needs.
- **A wedged build looks exactly like a working one.** Compare `ps -o etime=,%cpu=` of the
  `nix build` with the check's own timeout. Kill the process you started, by PID; never by name,
  because a shared machine may be running other people's VMs (§6).
- **Evaluate once, visibly, before anything long**: `nix eval --raw
  .#checks.x86_64-linux.<name>.drvPath`, then `nix build '<drv>^*'`. A background build picks
  up whatever state the tree is in when it evaluates (§5).

## CI and your own runner

- On a pull request, hosted jobs run on GitHub's runners. The install checks and edge's VM
  verification run on the project's self-hosted runners, shared and capped at two installs at a
  time. Batch your pushes: every push cancels and restarts your own run.
- Fork code never runs on the self-hosted runners. If your pull request can change an install,
  its install check fails with a message asking a maintainer to review the diff and run the
  install from a branch of this repository; ask for that in the pull request, and the job
  passes on a re-run once that install has. A pull request that cannot change an install skips
  it.
- To test workflow changes yourself, a self-hosted runner registered to your fork, on a NixOS
  machine with KVM, can run the self-hosted jobs. Workflow and CI-gate changes in this
  repository need a maintainer (§11 (What not to do without asking a human)).

The history behind the local-build tiers and the runner rules is in
[§6's lesson page](../../../docs/internals/lessons/06-running-the-checks.md), and the CI
rules themselves in [`.github/AGENTS.md`](../../../.github/AGENTS.md).
