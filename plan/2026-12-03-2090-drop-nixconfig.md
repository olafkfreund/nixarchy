---
status: approved
issue: 2090
spec: spec/2026-12-03-2090-drop-nixconfig.md
coders:
  1: manager  # two files, about 30 deleted lines; smaller than a handoff's re-read
tiers:
  1: light  # mechanical deletion in two files, with checks.why-pointers and checks.cache-keys
reviewers:
  - codex  # plan reviewer (agent-team default)
  - codex  # diff reviewer: the manager implemented, so another provider reviews
---

# Plan: drop the flake's nixConfig

The approved decisions:

- **Remove `nixConfig` from `flake.nix`.** For a user not in `trusted-users`, the daemon discards its keys, so it never delivered the caches and only produced two warnings on every evaluation.
- **Leave a one-line comment in its place** so it is not re-added by reflex.
- **Delete its section in `docs/internals/flake.md`.**
- **Change nothing in CI**, `setup-nix` included: its `accept-flake-config = true` goes inert and stays (§11).
- **Do not use these alternatives:** trusting the user (the owner declined), keeping only the substituters (refused under `require-sigs`), or `--quiet` in `.envrc` (it hides real warnings).

## Steps

1. Make two edits.
   - **`flake.nix` lines 4–14:** replace the `# Why: docs/internals/flake.md#for-the-person-who-has-never-seen-this-repository-` line and the whole `nixConfig = { … };` block with:
     ```
     # No nixConfig: the daemon drops its keys for untrusted users, so it only warned (#2090).
     ```
   - **`docs/internals/flake.md` lines 41–63:** delete from `<a id="for-the-person-who-has-never-seen-this-repository-"></a>` up to, but not including, `<a id="deliberately-unpinned-unlike-hyprland-sops-nix-and"></a>`. That removes the anchor, the heading, the code block, both paragraphs and the trailing blank line.

   Verify with the Tests below.

   **Traps:**
   - A new or changed file must be `git add`ed before a flake evaluation (§5).
   - A `.nix` edit can be reformatted by the editor hook: run `nix fmt`, then read `git diff --stat` (§5).
   - Build the checks one at a time under `flock /mnt/data/vmtest/codex-build.lock` (§6, cheap tier).

## Tests

- **§1 proof:** cover both warning paths, each evaluation with `--option accept-flake-config false`, stdin closed, `XDG_DATA_HOME` set to an empty temp directory, and stderr captured. Each evaluation must exit 0, so that an evaluation failure cannot pass as "no warning".
  - **Untrusted path:** with no saved answers, on the commit before step 1, the client warning `ignoring untrusted flake configuration setting` appears once for `extra-substituters` and once for `extra-trusted-public-keys`: the red case. After step 1, it appears zero times.
  - **Saved-trust path (the owner's case):** write a `nix/trusted-settings.json` in that directory saving `true` for both settings. Before step 1, the daemon warning `ignoring the client-specified setting 'trusted-public-keys'` appears. After step 1, it appears zero times.
  - The before runs are the break: they are the tree with the block present. Capture both outputs for the PR.
- **Checks:** `nix build .#checks.x86_64-linux.why-pointers` and `.#checks.x86_64-linux.cache-keys` pass, and so does every target `generated-checks.sh generated` prints.
- **Formatting and lint:** `nix fmt -- --ci`, statix and deadnix are clean.

## Risks

- **A trusted or single-user caller loses the cache offer**, on first use of `#try`, `#doctor` or `#vm`.
  - For `#try`, the loss starts before the ISO dry-run fallback, because the launcher itself is realised first. Its closure is mostly QEMU and OVMF from nixpkgs, which cache.nixos.org serves anyway.
  - Untrusted callers never had the offer, so nothing changes for them.
- **Keeping only the substituters** would still help a host that already trusts the keys, as CI does. It would also keep the warning for every untrusted user, which is what this task removes.

## Plan review (Codex)

Codex reviewed read-only and confirmed the edit ranges, that nothing else reads `nixConfig`, and that both checks still cover the tree.

| Finding | Severity | Verdict | Change |
|---|---|---|---|
| The proof could pass without exercising the warning | High | Confirmed | It now covers both warning paths, pins the setting, and requires exit 0 |
| `#try`'s launcher closure comes before the ISO fallback | Medium | Confirmed | Added to Risks |
| The reason for rejecting substituters-only was too broad | Low | Confirmed | Reworded in Risks |

## Rollback

Revert the commit. Nothing outside the flake reads `nixConfig`.
