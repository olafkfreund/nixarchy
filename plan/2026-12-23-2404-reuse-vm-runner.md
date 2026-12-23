---
status: draft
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

- **O1.** A second start of a built-in template, from the same nixarchy commit, does not
  evaluate a flake and needs no network. This also holds for another VM of that template.
- **O2.** A runner is never reused when it could be a different one: another commit, another
  template, KVM or TCG, a dirty tree, an unfree run, a checkout, or the fallback to `main`.
- **O3.** Runners of older commits do not stay rooted once a newer one is saved.

## Design

- After a successful `nix build "$flakeUrl#$attr"`, `build_vm` also roots the result at
  `$stateDir/.runners/<rev>-<attr>`. `attr` already tells KVM and TCG apart.
- Before that build, it looks for this link. If the link leads to an executable
  `bin/microvm-run`, it roots that path at `$dir/current` with `nix-store --realise
  --add-root` and records the build source as `cached`.
- It saves and reuses only when `self ? rev` holds and `NIXPKGS_ALLOW_UNFREE` is unset. An
  unfree run is impure, so its result can depend on more than the commit.
- Saving removes links in `.runners` whose name has another commit. A running VM keeps its
  own `current` link, so its store paths stay protected.
- A missing or broken link means the build runs as today. The host's prebuilt runner is
  still tried first.
- Cost to know: the newest runner stays rooted after `nixarchy vm rm`. For
  `nixarchy-desktop` that is up to 17.7 GiB, much of it shared with the host.
- Rejected: dropping `vm.prebuild`. It still gives a fast first start, which some hosts want.
- Rejected: relying on Nix's own evaluation cache. The 19 s second start already used it.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 no evaluation on the second start | `checks.microvm-template`: the stub records no flake build | pre-merge |
| O2 no wrong reuse | the same check, one case each: commit, template, TCG, no rev, unfree, fallback | pre-merge |
| O3 old runners are released | the same check: a link for another commit is gone after a save | pre-merge |

## Steps

1. `pkgs/microvm.nix`, `build_vm`; `tests/microvm-template.nix`, beside the cases for #2088 →
   verify by building `checks.x86_64-linux.microvm-template`
   Deps: none
   Traps: the new test must fail before the change. `list` must not show `.runners` as a VM.
   The stub `nix` accepts only `build … --out-link`, so it may need `nix-store` too. The
   fallback to `main` must never be saved.
   Skills: nixarchy-contribute
2. `modules/apps.nix`, the `vm.prebuild` description, and `docs/manual/try-it-in-a-vm.md`: say
   that later starts reuse the runner, so `vm.prebuild` matters only for the first → verify by
   the documentation checks
   Deps: 1
   Traps: read `docs/AGENTS.md` and `modules/AGENTS.md` first
   Skills: nixarchy-contribute

## Post-merge

1. When nixos_config takes the new nixarchy, measure a second start on razer, then decide
   whether p620 and razer still want `vm.prebuild`.

## Tests

`checks.x86_64-linux.microvm-template`, and one real start and restart of a `shell` VM.

## Rollback

Revert the commit. Links left in `.runners` are harmless and can be deleted.

## Deviations

None yet.

## Evidence

## Review triage
