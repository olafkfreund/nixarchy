---
status: approved
issue: 2045
spec: spec/2026-12-01-2045-kitty-managed-config.md
coders:
  1: "codex — build the consumer fixture that reproduces the ownership loss with the current pin"
  2: "codex — fix the shared helper in its owning repository and run the fixture against that change"
  3: "codex — pin the verified upstream commit and confirm the consumer ships it"
  4: "codex — document opt-in theming and recovery and rehearse the instructions in a disposable home"
tiers:
  1: "heavy — preservation of Home Manager links depends on a regression check whose failure has yet to be demonstrated"
  2: "heavy — the activation currently replaces user-owned paths and the new preservation check must pass for all three callers"
  3: "light — two mechanical pin edits verified by the regression check established in steps 1 and 2"
  4: "heavy — the recovery procedure moves an existing user config that may contain the only copy of local edits"
reviewers:
  - "Claude (plan) — check the activation fixture, ownership assertions and two-repository landing order against the approved spec"
  - "Claude (independent diff review) — use a fresh reviewer from a different provider than the Codex implementer to review both diffs and the old-pin and final-pin evidence"
files:
  - plan/2026-12-01-2045-kitty-managed-config.md
  - tests/terminal-config-activation.nix
  - .github/scripts/generated-checks.sh # Claim the new VM check
  - .github/workflows/build.yml # Run it in the existing hosted box-vms job
  - flake.nix
  - flake.lock
  - docs/manual/plugins.md
  - "nixarchy-omatheme (separate repository): modules/nixos.nix"
dependencies:
  - flake.nix
  - flake.lock
---

# Plan for #2045 — Preserve managed terminal configs during activation

The consumer imports `inputs.nixarchy-omatheme.nixosModules.default` in `modules/nixos.nix` around line 385. That dependency owns `nixarchyThemeEngineTerminals`. Keep the activation after `linkGeneration`. For Kitty, Foot and Ghostty, an existing entry at the config path belongs to the user. Only an absent path for an enabled, installed terminal receives a default.

## Steps

1. **Reproduce the failure in the consumer with the current pin.** Register `checks.<system>.terminal-config-activation` beside `home-manager-writers` in `flake.nix` around lines 2508–2512. Add `tests/terminal-config-activation.nix`, following the real NixOS Home Manager service pattern in `tests/keyboard-boot.nix` around lines 6–36 and 147. Claim the check in `.github/scripts/generated-checks.sh` and run it in a dedicated suite within the existing hosted `box-vms` matrix, using its existing KVM setup. Keep triggers, required status names and timeouts unchanged. The consumer PR needs the owner to merge this CI routing change. Use a minimal disposable guest with Home Manager and the pinned `nixarchy-omatheme` module, an explicit theme-engine user and isolated home and XDG state. Run the generated activation through the guest's Home Manager service. Declare all three configs with `home.file` or `xdg.configFile` for the managed-link case. Add a fixture-only activation entry ordered after `linkGeneration` and before `nixarchyThemeEngineTerminals` to record each link's identity, immediate destination and target bytes. Check those observations after the service completes. Use separate fixture configurations for cases where Home Manager must leave the config path undeclared. Implement the matrix in **Tests**.

   **Acceptance proof.** With `51fb12943b66389da778af42926e06e80691dd53` still pinned, run the focused check. Capture the pre-bridge evidence that `linkGeneration` created the links and the post-activation assertion identifying a terminal whose link became a regular file. Run the managed-link case first so an unrelated fixture failure cannot stand in for this reproduction.

   **Traps.** Comparing bytes follows a symlink. Check link identity and `readlink` separately. Run the production activation with its real ordering. A copied helper or a shell invocation of the activation entry alone cannot exercise `linkGeneration`.

2. **Fix the helper in `nixarchy-omatheme`.** In the dependency's `modules/nixos.nix` around lines 462–527 at the old pin, remove the branch that resolves a symlink, installs its target into a temporary file, rewrites includes and moves the file over the link. Return success immediately when `[ -L "$config_path" ] || [ -e "$config_path" ]`. Retain the existing `cfg.targets` gates, installation requirement, using `system.path` from the same NixOS generation and the Home Manager activation `newGenPath/home-path` to check for `bin/$kind`. The default HM activation PATH deliberately excludes these terminal executables. Use absolute generation paths and verify the checks with real `environment.systemPackages` and `home.packages` fixtures, `run` handling, default contents and `after = [ "linkGeneration" ]`. Remove the unused runtime-path argument from the helper and its three calls.

   **Acceptance proof.** Run the step 1 check against the candidate checkout with `--override-input nixarchy-omatheme path:/absolute/path/to/candidate --no-write-lock-file`. Require every matrix case to pass. Review and land the helper change in `nixarchy-omatheme` first. If landing changes the commit ID, rerun the check with an override pointing at the exact landed revision before using it in step 3.

   **Traps.** `-e` alone misses dangling links. Check ownership before any temporary-file operation. Keep the change inside the shared Kitty, Foot and Ghostty helper. The adjacent Alacritty activation has separate behavior.

3. **Pin the verified upstream revision in the consumer.** Replace the commit in the `nixarchy-omatheme` URL in `flake.nix` around lines 30–35. Refresh its entry in `flake.lock` around lines 962–985. Preserve the existing input follows and inspect the lock diff and retain the nested `omarchroma` pin unless the proposed dependency commit deliberately requires changing it, in which case revise the plan before continuing.

   **Acceptance proof.** Confirm the URL and the lock node's `original.rev` and `locked.rev` name the same full landed commit verified in step 2. Run the focused check with the committed input selection and no override. Record the old and new SHAs with their red and green results.

   **Traps.** The URL itself pins a SHA. Refreshing only the lock cannot select the fix. Keep the consumer PR open until the dependency has landed and the unoverridden check passes.

4. **Document and rehearse recovery.** Extend “Runtime themes” in `docs/manual/plugins.md` around lines 385–393. Explain the absent-path default and show the opt-in lines below for users to place in their declarative config. Document Home Manager’s “would be clobbered” and “would be clobbered by backing up” errors. For an already replaced config, first confirm that the corrected pin is selected and Home Manager still declares the affected path. As the owning user, require a regular file and explicitly reject a symlink. Create a unique backup directory beside the config with `mktemp -d`, move the file with `mv -nT -- "$config_path" "$backup_dir/${config_path##*/}"`, and verify the backup exists and the original path is absent, including `! -L`, before continuing. Print the backup path. Run the user's normal `sudo nixos-rebuild switch --flake <flake>#<host>` and verify the restored config with `test -L` and `readlink`. Keep the backup for comparing and incorporating local edits.

   **Acceptance proof.** Extend the disposable guest to rehearse the documented move and restore in the same VM test with a declared config, a regular replacement containing unique edits and a pre-existing backup containing different bytes. Verify both backups retain their original bytes and the corrected generation restores the declared link. Repeat the guard with a live link and a dangling link and verify both are left in place.

   **Traps.** `test -f` follows live links. A no-clobber move can skip its destination, so verify the move before rebuilding. If the rebuild fails, retain the backup and report its location. Land the consumer check, pin and docs together after step 3 passes.

## Tests

From the consumer, run `nix build -L --no-link .#checks.x86_64-linux.terminal-config-activation` for the old-pin reproduction and final-pin acceptance. Use the same fixture and assertions for the candidate override. Capture the actual command exit status and failing assertion in the PR.

Exercise each row for each terminal. For the installed and missing cases, declare or omit the terminal in the fixture’s real system and Home Manager packages. Cover both generation paths and keep the normal restricted activation PATH.

| Starting state | Required observation after activation |
|---|---|
| Config declared by Home Manager | The link created by `linkGeneration` survives with the same device and inode, immediate destination and target bytes. |
| Undeclared dangling symlink | Activation succeeds. The entry remains a symlink to the same missing destination. |
| Undeclared regular file with local edits | The same regular file remains with identical bytes. |
| Absent, enabled and installed | Activation creates a regular file with the exact default below. Run the service again and compare device, inode and bytes to detect replacement with identical content. |
| Absent, enabled and missing | The config path remains absent, including a symlink check. |
| Absent, disabled and installed | The config path remains absent, including a symlink check. |
| Absent, disabled and missing | The config path remains absent, including a symlink check. |

| Config under `~/.config/` | Expected default and declarative opt-in |
|---|---|
| `kitty/kitty.conf` | `include ~/.config/omarchy/runtime/kitty.conf` |
| `foot/foot.ini` | `[main]` followed on the next line by `include=~/.config/omarchy/runtime/foot.ini`. In an existing config, place the include in its `[main]` section. |
| `ghostty/config` | `config-file = ~/.config/omarchy/runtime/ghostty.conf` |

## Rollback

Before the consumer lands, withdraw the candidate pin if verification fails. After landing, reverting `flake.nix` and `flake.lock` together selects the old destructive activation again. Keep affected hosts on the corrected generation while resolving a regression. If the upstream change needs replacement, verify and land the replacement there first, then update the consumer pin through the same focused check. A generation rollback cannot recover user edits from a replaced regular file. Preserve the recovery backup.

## Deviations

None. The red/green runs and recovery rehearsal are implementation acceptance criteria and have not been executed during planning.
