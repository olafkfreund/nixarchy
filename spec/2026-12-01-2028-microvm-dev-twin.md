---
status: approved
issue: 2028
intent: intent/2026-12-01-2028-microvm-dev-twin.md
---

# Spec: Rebuild the owner's development environment inside a MicroVM

## Design

The owner declares a dev twin in the guest flake by explicitly naming the portable Home Manager modules they have reviewed. They can exclude individual modules from that selection before Home Manager imports them. Review covers each selected module’s imports, file sources, packages, services, and activation actions. The guest flake takes its inputs from this declaration. It never discovers configuration through the invoking user’s `$HOME`, active Home Manager generation, or live host configuration.

A guest NixOS module applies the resulting selection through `home-manager.users.dev`. Home Manager builds and activates the selected shell, packages, aliases, and application settings in the guest’s own `/home/dev`. The guest flake supplies a Home Manager module compatible with its pinned nixpkgs. The owner can choose another compatible module set, shell, or package selection. Available package paths can be reused through the guest’s existing read-only Nix store.

For a permanent VM, the owner adds the guest NixOS module to `programs.nixarchy.services.microvm.machines.<name>.modules` alongside the chosen template. For a disposable VM, the owner uses `lib.mkMicrovm` with `system`, `template`, and `modules` to build the runner and declares it under a profile name. The owner registers the name and available prebuilt runner variants in host configuration. The registry supplies the store paths, retains their closures, and rejects names that collide with built-in templates. The caller selects that profile through `nixarchy vm create <name> --template <profile>`. The CLI in `pkgs/microvm.nix` currently validates names against the built-in catalogue and resolves runners from the project flake. Supporting an owner-declared name and resolving it to the owner’s prebuilt runner is part of this design. An unavailable owner runner produces an error. Ordinary template names retain their current behavior.

Selecting the profile grants no additional permissions. Project shares, scoped credentials, and per-run agent forwarding each require their own explicit grant. Selecting a project or a profile never implies access to project secrets. The host home, its activation state, and live credential sources stay outside the guest.

## Alternatives rejected

Mounting the owner’s home or reusing an active Home Manager generation would bring host paths and session state into the guest. Importing the entire host configuration and filtering its outputs would allow an imported module to read private inputs or add them to the closure before filtering. Capturing the current home when a disposable VM starts would also make its contents depend on who launched it.

## Risks

A reviewed module can later gain a transitive import, embed a private file in a store object, or activate a host-only service. Changes to its imports and inputs therefore need the same owner review as the original selection. The read-only store prevents writes and still permits reads of accessible objects. Secret material must stay out of store inputs. A module that relies on host hardware, a graphical session, or options unavailable at the guest’s pins needs to be excluded or replaced with a compatible choice.

## Verification

Use a portable fixture that provides a package, a shell alias, and an application setting with a known value. Pair it with a synthetic host-only module that installs a uniquely identifiable file and user service. Include both in the reviewed fixture selection and exclude the host-only module. A control run with the exclusion removed must expose its file, service, and store dependency so the absence checks can detect a regression.

Exercise both user paths with the same fixtures: a disposable VM selected by template name and a permanent VM declared through `machines.<name>.modules`. In each guest, verify that `dev` can run the package, invoke the alias in its configured shell, and read the expected setting. Confirm that `$HOME` resolves to `/home/dev`, that `dev` owns it, and that a write there leaves the synthetic host home untouched.

In each mode, check that the excluded file and unit definition are absent, the service is inactive, and the fixture’s unique store object is absent from the guest’s runtime closure. Inspect the mount sources for the synthetic host home, activation state, and credential directory. Confirm that the store mount is read-only and that selecting the profile alone exposes no project secret or forwarded agent socket.

Evaluate an alternative owner selection against its supported guest pins and confirm that its settings reach `dev`. Exercise an ordinary template without a profile and verify its normal runner selection. For an owner profile, verify that the disposable selector resolves the declared runner for the chosen acceleration mode and reports an unavailable runner by name.
