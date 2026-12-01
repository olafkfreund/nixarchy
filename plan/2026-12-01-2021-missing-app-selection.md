---
status: approved
issue: 2021
spec: spec/2026-12-01-2021-missing-app-selection.md
coders:
  1: codex # Preserve the existing selection writer while adding first-use recovery.
  2: codex # Exercise the shipped command through the existing fixture.
reviewers:
  - agy # Check that the plan covers atomic publication and every approved spec decision.
  - claude # Independently check implementation behavior and regression evidence.
files:
  - modules/apps.nix
  - tests/app-selection.nix
  - plan/2026-12-01-2021-missing-app-selection.md
dependencies: []
---

# Plan: Recover a missing app selection file

Use branch `fix/2021-missing-app-selection` in
`/mnt/data/vmtest/codex-2021-app-selection`. The curated selector should
prepare an app choice in the active XDG configuration directory when
Home Manager has not yet seeded the file. It should recover from the shipped
readable template and report actionable errors. Applying the selection
remains the user's normal next step.

## Steps

1. **Recover from the catalogue in the shipped selector.**
   At `modules/apps.nix:2401–2463` keep the XDG/HOME path and its
   `NIXARCHY_TEMPLATES` override, the app ID syntax check, lock, EXIT
   cleanup, notifications, queued count, and rebuild guidance. Reuse the
   two existing sed edits through a single argument array. For an existing
   regular destination, retain the same `insertMissingAppRow` and
   `nx_sed` path, the already-enabled short circuit, and the existing
   inode, mode, and valid writable-link behavior.

   For an absent selection, refuse an existing non-regular entry or
   dangling link. Require a readable regular template and an exact
   `#@ <id>` row before creating the configuration directory. For an
   absent or unreadable template, explain that applying or rebuilding
   with the Nixarchy module restores the catalogue. Keep an unknown ID's
   explicit catalogue error. Write the current template with the two
   enable edits to a mode-0600 temporary regular file beside the target.
   Publish with GNU `ln -T -- "$tmp" "$file"` under the writer lock and
   remove the staging name through cleanup. A competing destination
   causes a clear refusal and a retry message. Handle failures when
   making the directory, staging, editing, or publishing. Continue through
   the existing success path only after publication succeeds.

   Use the already-available GNU Coreutils and Bash. Escape Bash array
   expansion in the Nix indented string. Leave Home Manager's normal activation at
   `modules/home.nix:1402–1420` alone. Keep other missing-file guards
   and app actions outside this change. The fixture in Step 2 builds the
   real shell application and runs its packaged ShellCheck.

2. **Prove recovery, refusal, and preservation.**
   At `tests/app-selection.nix:19–61` extend the existing shipped-command
   fixture. Use an isolated fresh XDG path, private runtime state, and a
   known template. Select a default-on row that is commented with `false`.
   Assert mode 0600, successful parse with `nix-instantiate --parse`,
   exact enabled row, and byte equality of all other content with the
   template. Confirm the template is untouched and the command reports a
   queued selection. Launch two valid selections for different IDs
   against one fresh path and wait for both Bash processes. Require both
   choices to survive. Exercise missing template, unknown syntactically
   valid ID, and dangling-link refusals. Assert precise useful guidance
   and unchanged or absent destination as appropriate. Preserve existing
   tests for older catalogue rows, already-enabled selections, and
   inode/mode preservation.

   Run the new fixture on unchanged selector code first and capture its
   named failing checks. Then restore or add the selector fix and require
   the same fixture to pass. Build from a clean task or detached scratch
   worktree under `/mnt/data/vmtest`. Use Bash and preserve command exit
   codes when capturing red and green output.

3. **Review and land through a protected PR.**
   The manager records the two exact results and the fresh independent
   diff review. Link intent, spec, and plan and include `Closes #2021`.
   Require protected checks to pass on the PR head before merge. Keep the
   issue open if verification is incomplete.

## Tests

- `nix fmt -- --ci` and `git diff --check`.
- `nix build --no-link .#checks.x86_64-linux.app-selection` on the test-only
  scratch state and the fixed state. The first run must show the missing
  selection case fail. The second run must pass the recovery, refusal,
  concurrency, and existing writer assertions.
- `nix build --no-link .#checks.x86_64-linux.home-activation-writes` verifies
  the existing activation path still passes.
- Use the repository's generated and claimed pre-push checks relevant to
  the selector. Run cheap local checks singly under
  `/mnt/data/vmtest/codex-build.lock`. Before p620 package-tier work check
  both `vm-host-free.sh install` and `vm-host-free.sh edge` against
  `olafkfreund/nixarchy`, the current runner and VM state, and load below
  48. Treat an unavailable response as unknown. Record hosted-only
  checks at their exact GitHub head. Keep the existing CI wiring.

## Rollback

Revert the implementation and its regression tests through review. An
already-created valid selection stays user-owned and can continue to be
applied or edited. Reverting code does not remove the file.

## Deviations

None yet.
