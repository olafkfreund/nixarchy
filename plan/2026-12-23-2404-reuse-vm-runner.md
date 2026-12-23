---
status: approved
issue: 2404
tiers:
  1: "standard — new local logic in one shell function, with a regression test that fails first"
  2: "light — documentation of the new behaviour"
reviewers:
  - "codex (plan) — agent-team policy: not every step is light"
  - "codex (diff) — agent-team diff review"
files:
  - plan/2026-12-23-2404-reuse-vm-runner.md
  - pkgs/microvm.nix
  - tests/microvm-template.nix
  - modules/apps.nix
  - docs/manual/try-it-in-a-vm.md
dependencies: []
---

# Plan: `nixarchy vm run` reuses the runner it already built

## Why

`nixarchy vm run` evaluates the pinned flake on every start, unless the host prebuilds the
template. On razer, `nixarchy-desktop` took 85 s to build on the first start and 19 s on the
second, when there was nothing left to build. It also needs the network.

`programs.nixarchy.vm.prebuild` avoids that, but adds the guest to every evaluation of the
host: 19 s of p620's 76 s, and 20 s more on razer.

## Proposed outcome

- **O1.** A second start of the same VM, from the same nixarchy commit, does not evaluate a
  flake and needs no network.
- **O2.** A runner is never reused when it could be a different one: another commit, system or
  template, KVM or TCG, `NIXPKGS_ALLOW_UNFREE` set or not, a dirty tree, a checkout, or the
  fallback to `main`.

Not covered: the first start of a new VM still evaluates. `vm.prebuild` stays the answer there.

## Design

- Each VM already keeps its runner rooted at `$dir/current`. After a successful
  `nix build "$flakeUrl#$attr"`, `build_vm` writes `$dir/built`: the commit, the system, `attr`,
  whether the run was unfree, and the store path `current` points at. `attr` already tells KVM and TCG apart.
- Before that build it reads `$dir/built`. It skips the build when all five still match and
  `current/bin/microvm-run` is executable, and records the build source as `reused`.
- Any other build moves `current`, so the recorded path no longer matches and nothing has to be
  cleared. A missing or odd file means the build runs as today.
- It writes and reads only when `self ? rev` holds. The host's prebuilt runner, profiles and
  checkouts return earlier.
- An unfree run reuses only an unfree runner. The first version of this plan excluded these
  runs, but the owner's hosts all set `NIXPKGS_ALLOW_UNFREE=1`, so it never helped them (found
  with a real VM; the owner approved this change on 2026-12-23). Known limit: an unfree run is
  impure, so a change to another setting it reads, such as `NIXPKGS_CONFIG`, is not noticed
  until nixarchy is updated.
- No new root and no shared state: `run` and `run --detach` both hold the VM's lock here, and
  `nixarchy vm rm` removes the file with the VM.
- Rejected: one saved runner per template, shared by all VMs. New VMs would start fast too, but
  it needs its own lock, pruning and a root that outlives the VM (up to 17.7 GiB for
  `nixarchy-desktop`). The first draft had this; the Codex review found the races.
- Rejected: relying on Nix's evaluation cache. The 19 s second start is what is left with it.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 no evaluation on the second start | `checks.microvm-template`: with flake builds made to fail, a second start works and `current` is the same path | pre-merge |
| O2 no wrong reuse | the same check: from a saved runner, one case per difference in O2, each must build | pre-merge |

## Steps

1. `pkgs/microvm.nix`, `build_vm` and the `set-template` message ("rebuilds it");
   `tests/microvm-template.nix`, beside the cases for #2088 → verify by building
   `checks.x86_64-linux.microvm-template`
   Deps: none
   Traps: the O1 case must fail before the change. The stub makes its runner under
   `current.fixture`, so give the cases distinct store-path runners. The existing case named
   `fallback` succeeds at the pin: O2 needs one where the pin fails and `main` works, then a
   retry that builds the pin.
   Skills: nixarchy-contribute
2. `modules/apps.nix`, the `vm.prebuild` description, and `docs/manual/try-it-in-a-vm.md`: later
   starts of the same VM reuse its runner; `vm.prebuild` still covers the first start of new VMs →
   verify by the documentation checks
   Deps: 1
   Traps: read `docs/AGENTS.md` and `modules/AGENTS.md` first
   Skills: nixarchy-contribute

## Post-merge

1. When nixos_config takes the new nixarchy, measure a second start on razer, then decide
   whether p620 and razer still want `vm.prebuild`.

## Tests

`checks.x86_64-linux.microvm-template`, and one real start and restart of a `shell` VM
with `NIXPKGS_ALLOW_UNFREE=1`.

## Rollback

Revert the commit. A leftover `built` file is ignored and goes away with its VM.

## Deviations

- Step 2: the manual text about `vm.prebuild` is in `docs/manual/sandboxes.md`, not
  `docs/manual/try-it-in-a-vm.md`, so that is the page changed.
- Step 1: the record holds the value of `NIXPKGS_ALLOW_UNFREE`, not only whether it is set.
  nixpkgs allows unfree for `1` only, so `0` and `1` give different runners (diff review F1).

## Evidence

- 1: `nix build .#checks.x86_64-linux.microvm-template` → exit 0
- 1 red: `the same check, before the pkgs/microvm.nix change` → "a second start of an unchanged VM ran nix"
- 1 red: `the same check, with every condition of the reuse removed` → each "never reuse" case fails: other-commit, other-system, tcg, dirty-tree, unfree, other-template, after-main-fallback, checkout
- 1 red: `the same check, new cases on the code before the diff review` → unfree-off and odd-record fail
- 2: `nix build .#checks.x86_64-linux.{doc-options,docs-lists,nixarchy-options,option-descriptions}` → exit 0
- O1: `nixarchy vm run --detach` twice on p620, `shell`, `NIXPKGS_ALLOW_UNFREE=1`, second run behind a dead proxy → build step 13 ms, source `reused` (first start about 5 s)
- O2: `nix build .#checks.x86_64-linux.microvm-template` → exit 0

## Review triage

- codex-plan r1: 4 findings
- codex-plan r1 F1 [blocker] the key omits the system => fixed (plan/2026-12-23-2404-reuse-vm-runner.md)
- codex-plan r1 F2 [blocker] shared saving and pruning can race => fixed (plan/2026-12-23-2404-reuse-vm-runner.md)
- codex-plan r1 F3 the checks could pass on a stale link => fixed (plan/2026-12-23-2404-reuse-vm-runner.md)
- codex-plan r1 F4 the `vm.prebuild` text claims too much => fixed (plan/2026-12-23-2404-reuse-vm-runner.md)
- codex-diff r1: 3 findings
- codex-diff r1 F1 `NIXPKGS_ALLOW_UNFREE=0` and `=1` share a record => fixed (pkgs/microvm.nix)
- codex-diff r1 F2 Nix's `system` setting can differ from the recorded system => rejected: the command ships inside the host it runs on, and a runner for another system would not start there
- codex-diff r1 F3 writing the record follows a FIFO or symlink => fixed (pkgs/microvm.nix)
