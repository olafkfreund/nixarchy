---
status: approved
issue: 1985
intent: intent/2026-11-30-1985-current-quattro.md
---

# Spec: Resume promotion of current Omarchy quattro

## Design

Integrate the approved `5f40baeff9de62c7d67effa9006f3717a9067c5b` carry first. The current-quattro carry starts from that work and includes current main. Pin the upstream quattro head observed on November 30, `885482ad0c17a54e8fdc4f4fe7998a21a911f14a`, in the input URL, Omarchy version literal and lockfile. This update leaves other inputs pinned. The published edge and edge-candidate refs both pointed at `89ab231e` when this spec was drafted. That revision carries Omarchy `745271ccd293fc2e7a233b269004a9926a5c6cb4`, which is also main's `v4.6.0-rc1` tag pin at main `bd2fcbb4`. Recheck these refs at implementation and promotion. If upstream advances, finish verification of the named candidate and let the normal workflow test the new head. A further carry for a red newer head needs its own reviewed changes.

Use `data/omarchy-packages.nix` to record `maplemono-nf-cn-basic` as an edge-only omission. The Arch basic package is part of upstream's China-edition provisioning. Keep the Maple Mono CN Install row classified in `data/menu-exceptions.nix` and unavailable as an Arch package install. Keep NixOS's existing declarative font selection. Disable the upstream Global and China switch menu actions and make `omarchy-region-set` report that the Arch mirror and provisioning switch is unavailable. Classify the shipped command in `data/bin-ledger.nix` from its actual behavior.

Use `data/etc-overlay.nix` to classify `etc/initcpio/install/omarchy-kms` as an upstream mkinitcpio hook covered by NixOS's own initrd and KMS configuration. Classify `etc/sudoers.d/omarchy-chromium-claude` as an Arch-only rule. An inert copy can remain in the packaged upstream tree for auditing. Keep both files out of the active NixOS system. The account-add flow keeps linking the selected Claude account and its launcher. Remove its new automatic Chromium extension installer invocation. Direct invocation of `omarchy-install-chromium-claude` should give the same declarative extension guidance as the existing 1Password command and exit before escalation. Keep Chromium configuration in the existing module or the user's own declarative options.

Leave the automatic hidden-browser service inactive. Its unit and executable assume Arch paths and its restart helper can signal several browser processes owned by the user. Disable the browser process menu action and keep automatic restart calls out of NixOS sign-in, update and extension setup paths. Keep the 1Password declarative extension guidance as the end of that setup path. Carry the power actions' authorisation-before-window-close behavior and omit the stop of the unshipped browser service. Keep user-visible agents, bar, dock and greeter changes where they work with the existing NixOS runtime. The active power and agent-account patch hunks retain exact context at the observed pin. Refresh a hunk only when the exact package check shows that it needs it.

Record the following edge-only decisions in `data/user-migrations.nix`. Keep the existing followed command rows in `data/user-migration-commands.nix`. The new calls use existing rows.

| Migration | Behavior |
| --- | --- |
| `1795602376` | Decline the automatic Chromium-to-Chrome offer queued at login. Preserve the user's default browser and the declaratively managed policy. |
| `1796064502` | Remove a stale agent launcher only if it is a regular user-owned file, matches the packaged launcher byte for byte, and the agent is absent. Preserve edited launchers, links and launchers for installed agents. |
| `1796068910` | Move the dock to the right only when the bar is at the bottom and the dock still has its implicit bottom position. Preserve an explicitly selected dock position. |
| `1796068911` | Set the upstream visibility default from the workspace layout only when both visibility and legacy autohide are unset. Preserve either existing setting. |

The dock migrations edit only a parseable, writable user-owned shell configuration. Skip absent or store-managed configuration and preserve symlinks and the rest of the JSON, including dock pins. Use the existing shell configuration writer and ownership checks. Leave the new upstream boot, system service and Chromium policy migrations outside the NixOS migration runner. Use the existing NixOS boot configuration, systemd options and browser policy as their source of truth.

Keep the earlier carry's greetd default on current quattro and main's SDDM default with its tag pin. Preserve the existing explicit display-manager opt-out and backend selection. The fleet remains pinned to its current tested configuration until the approved deployment candidate is available.

## Alternatives rejected

- Closing #1985 after the `5f40bae` promotion would leave the current upstream hold unresolved.
- Importing the upstream sudoers file, mirror switch, hidden-browser unit or boot hook would move persistent system state out of NixOS configuration.
- Adopting the upstream dock and launcher migrations verbatim would leave explicit user choices and ownership safeguards unproven.

## Risks

The new migrations touch user launchers and shell settings during activation. Docks configured in older profiles may omit a key even when the corresponding behavior was expected. The verification covers both the intended default changes and unchanged explicit settings. Menus, browser handoffs and power actions depend on the packaged commands, so their package checks must inspect the resulting scripts as well as the source. If promotion proves a newer upstream revision is still held, retain the verified edge revision and leave #1985 open.

## Verification

- On the exact committed candidate with `885482ad`, build Omarchy, every generated check and the affected claimed checks. Include package, bin, menu, etc and user-migration ledgers, the Home Manager ownership checks, options shards, `vm-toplevel`, and the session and greetd checks. Prove the targeted checks fail on the old behavior before restoring the fix. Confirm no active sudoers grant, boot hook, automatic extension installer or browser service. Verify the launcher and dock changes on mutable fixtures and unchanged managed or user-edited files.
- Restore only main's two Omarchy pin declarations and its Omarchy lock node in an isolated scratch tree. Repeat generated and cheap checks, lint and the affected session and display-manager checks. Confirm the package data can still evaluate with the older verified edge pin where the workflow needs it for fallback. Run the package and VM tiers only when their repository host gates permit them.
- With no edge run in progress, fast-forward the tested carry to `edge-candidate` and dispatch the normal promotion workflow with `from_candidate=true`. Inspect package, main-pin and verify job outcomes and the `edge-promotion` artifact. Match its candidate SHA to remote `edge` and inspect its Omarchy lock. A successful fallback is evidence only for the pin it actually verified. Let the report close #1985 when current quattro passes and is promoted.
- Apply the verified target through the existing fleet configuration on razer and p620, keeping each host's previous bootable generation. Check p620's runner and VM availability before activation. Verify the running system paths, the intended login backend and service health on both hosts. Use razer as the desktop canary before p620 and preserve its prior generation while verifying the login path.
