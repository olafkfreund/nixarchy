---
status: approved
issue: 2083
intent: intent/2026-12-03-2083-declarative-gaming-removal.md
---

# Safe hand-run gaming removal on NixOS

## Design

Use the existing `delegate` in `pkgs/omarchy/default.nix` to replace each shipped command’s *entire executable body* at packaging time. Keep its shebang and CLI discovery metadata, dropping `requires-sudo`. For a mapped app the body is exactly `exec nixarchy-app-disable <id>`. This uses the same selection writer as **Remove > Gaming**, propagates its exit status, and leaves the rebuild to the user through **Apply changes**. The IDs and targets come from `data/apps.nix` and `modules/apps.nix`.

| Shipped command | Selection ID or refusal | Existing NixOS target |
| --- | --- | --- |
| `omarchy-remove-gaming-battlenet` | Refuse | Battle.net has no curated ID. Its shared runner is `pkgs.umu-launcher`. |
| `omarchy-remove-gaming-epic` | Refuse where shipped, starting with RC3 | #2084 maps Epic declaratively. Heroic is a separate app. |
| `omarchy-remove-gaming-heroic` | `heroic` | `pkgs.heroic` |
| `omarchy-remove-gaming-lutris` | `lutris` | `pkgs.lutris` |
| `omarchy-remove-gaming-minecraft` | `minecraft` | `pkgs.prismlauncher` |
| `omarchy-remove-gaming-moonlight` | `moonlight` | `pkgs.moonlight-qt`, with the catalogue’s existing Quattro menu gate |
| `omarchy-remove-gaming-retroarch` | `retroarch` | Nixarchy’s RetroArch with 13 free cores |
| `omarchy-remove-gaming-steam` | `steam` | `programs.steam.enable`, subject to the existing unfree policy |

Each refusal prints one line to stderr and exits 1. For Battle.net use “Manage Battle.net in your NixOS configuration.” For Epic reuse the #2074 compatibility port’s exact line, “Manage game software declaratively in your NixOS configuration.” Coordinate with the RC3 replacement PR #2084 so RC3 ships one Epic refusal and RC2 gains no Epic command.

Record the ports as `patch` entries in `data/bin-ledger.nix` for the pins that ship them. Update the Battle.net deletion rationale in `data/menu-actions.nix` if it still describes the old helper. Preserve the generated menu routes and visibility, including #2084’s declarative Epic mapping.

## Alternatives rejected

A menu-only fix misses direct callers. Changing `omarchy-pkg-drop` would affect unrelated Arch package operations and comes too late for Battle.net, RC3 Epic and RC3 Steam. A confirmation prompt still permits deletion of saves. The existing writer and two refusals cover all eight commands without a new dispatcher.

## Risks

Battle.net can signal Wine before touching its prefix. RC3 Epic can kill the launcher and delete prefix-only saves. Steam dispatches a pre-remove hook, and RC3 can escalate to SIGKILL before touching either default or custom XDG library paths. Even a failed delegation must terminate the command before any upstream operation.

## Verification

- Extend `checks.menu-guidance` against packaged executables. Require all seven common commands on RC2 (`c3bc97e5`) and all eight on RC3 (`68a637db`). Require Epic absent from both source and package on RC2. On moving Edge compare the source inventory with the shipped commands and flag new or renamed gaming removers for classification. Recheck `bin-ledger`, `menu-actions` and the generated Remove actions on each pin.
- Before invoking a remover, compare its complete body and dispatch metadata with the expected delegation or refusal. Abort on any mismatch. Use a fresh temporary home and private XDG directories, including paths distinct from the defaults. Seed Steam libraries, Battle.net and Epic prefixes with saves, both Epic autostart entries, Heroic games, Lutris/Wine state, Minecraft worlds, Moonlight pairings and RetroArch saves. Include a symlink and its target. Compare paths, contents and link destinations before and after every call.
- Invoke each exact command with verified inert recorders for the selection writer, package and privilege tools, lifecycle hooks, deletion and process operations. Simulate running launchers with `pgrep` and a successful package drop. Require exactly one disable call with the fixed ID and its exact status on success and injected failure. Refusals require the specified stderr, status 1 and an empty call log. Every case requires intact sentinels and zero process probes or signals.
- Prove the check fails safely on a restored upstream body before execution. With an inert wrong-ID delegate, require a failure naming the command and mismatch. Restore the intended bodies and require the same fixtures to pass.
