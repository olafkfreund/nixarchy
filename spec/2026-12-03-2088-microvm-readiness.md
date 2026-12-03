---
status: approved
issue: 2088
intent: intent/2026-12-03-2088-microvm-readiness.md
---

# Spec — Measure disposable MicroVM startup and opt in to prebuilt runners

## Design

Add `programs.nixarchy.services.microvm.prebuiltRunners` in `modules/services/microvm.nix`. It defaults to `{}` and maps catalogue templates to explicitly selected variants. For example, `prebuiltRunners.shell = [ "kvm" ];` requests only the KVM shell runner. Validate names against `data/microvm-templates.nix` and variants against `kvm` and `tcg`.

When Nixarchy is enabled, build or substitute the selected `microvm-<template>` and `microvm-<template>-tcg` package outputs from `flake.nix` as dependencies of the system generation. An empty selection adds no runner dependency. Selecting a runner requires no declared machine, starts no service, and grants no host permissions. No host, installer profile, or template opts in by default.

Generate an immutable registry from those package references and bind it to the installed launcher in `modules/apps.nix`. Each entry identifies the Nixarchy source and full clean revision, the runner's locked input provenance, host system, template, variant, and exact runner store output. Derive these from the evaluation that supplies the runner. Verify that the effective runner inputs agree with the pinned source's lock graph for those inputs. If host overrides change the runner's inputs, leave that entry ineligible. A branch name, a stripped `dirtyRev`, or a revision label attached to an independently supplied path is insufficient. If the launcher cannot establish that the entry describes the same pinned package it would request, treat it as a miss. Keep the standalone `nixarchy-vm` package usable with an empty registry.

In `pkgs/microvm.nix`, make selection in the existing locked `build_vm` path shared by foreground and detached launches.

1. Read the VM’s current template and reuse the variant selected by the existing `/dev/kvm` preflight. Look up exactly that template and selected variant. A registered KVM runner cannot satisfy a TCG request, or vice versa.
2. For a matching pure request, require the registered store output to exist locally with usable `bin/microvm-run` and `bin/microvm-shutdown`. Establish `$dir/current` as a per-VM GC root for that exact output before launch. A store-only root operation on an already realised path is sufficient. The root must survive a host generation change and collection of the old generation. Continue through the existing launch, share checks, and detach handoff.
3. On a miss, use the existing `nix build … --out-link "$dir/current"` path, including its warning and retry against `main` when the pinned build fails. A nonempty `NIXPKGS_ALLOW_UNFREE` requests the existing `--impure` build and bypasses the registry. Failure to establish the root must never launch a previous `current`.
4. Preserve explicit `run --prebuilt <name>` precedence. It takes the existing handoff lock and launches the caller-prepared `current`, including a deliberately supplied test runner. It does no registry selection or build. An ordinary `run` always selects afresh, including after `set-template`.

### Readiness measurement

Use an opt-in benchmark harness around the ordinary foreground `nixarchy vm run <name>`. Drive the shipped guests through their existing serial console as `dev`. Use a fresh challenge per launch and accept only the expected computed response on a complete output line, so terminal input echo or a previous boot cannot satisfy the probe.

| Template | First observable action that establishes readiness |
| --- | --- |
| `shell` | The serial login shell executes the challenge and returns the correct response as `dev`. |
| `hyprland` | From that shell, `dev` successfully captures a frame from the live guest Wayland output with the template’s `grim`. Return the challenge response only after validating the captured image has nonzero dimensions. |

Take all timestamps on the host with the same monotonic clock. Start end-to-end timing immediately before invoking `nixarchy vm run`. Stop when the host receives the verified response. Record runner lookup separately, from entry to runner selection through successful establishment of `current`, including any evaluation, substitution, or build on a miss. An explicit benchmark-only timing output carries the two internal timestamps. Keep normal console output, stderr diagnostics, exit status, and existing JSON interfaces intact. Record timeout, early exit, and probe failure as failed samples. Document the option, timing method and the measured cost of prebuilding in `docs/manual/sandboxes.md`. Keep the timing comparison as an opt-in benchmark.

## Alternatives rejected

Reusing any executable under `$dir/current` would silently retain an old template, revision, variant, or caller override. Searching the store by package name has the same provenance problem. Prebuilding `shell`, both variants, or the whole catalogue by default would charge every generation for an optimization the operator did not select.

A runner lock, a successful detach, a serial banner, and an active compositor unit can all precede a working guest. The previously reported p620 figures of 8 seconds online and 4 seconds offline measured warm lookup only. They provide no end-to-end baseline.

## Risks

Registration moves realization cost and disk use into each opted-in generation. Report that cost separately from launch latency. A plain symlink to a generation-rooted runner would also expose a running guest to GC after a switch. An incorrect identity match could silently substitute a different guest, especially with dirty sources, overridden flake inputs, or an impure request. In each ambiguous case the launcher uses its existing build path.

## Verification

- **Module evaluation.** Extend `checks.options-microvm` to cover the empty default, a single selected pair, and invalid selections. Verify the generation references exactly the requested runner outputs and enabling prebuild alone creates no permanent VM or autostart unit.
- **Launcher fixture.** Extend `tests/microvm-template.nix` and its existing mutation fixture. Give the registered runner and a stale `current` distinguishable execution markers. On a hit, require the registered marker and arm the existing Nix stub to log and fail any evaluator, build, or flake invocation. If rooting uses a store command, allow only the root operation on the expected literal output. Exercise foreground, detach, and explicit `--prebuilt` with a different prepared runner. Vary revision, input provenance, template, and variant independently. Cover a missing or broken entry, `set-template`, and the unfree request. On misses assert the actual build arguments, out-link, and pinned-to-`main` retry. Deliberately disable the lookup and show the hit check fails before restoring it.
- **Real store and guest.** In a disposable store, remove the generation root and collect after a registered launch. Verify the per-VM root still protects the runner and guest closure through `stop`. `tests/microvm-work-slots.nix` demonstrates real disposable TCG launch with a prepared `current`. `tests/microvm-boot.nix` boots a declared guest over SSH. Neither measures ordinary disposable startup. Use the benchmark to prove both readiness actions on the packaged guests, including a negative control where the shell starts but the graphical probe cannot capture a frame.
- **Cold and warm comparison.** Use identical disposable benchmark-host snapshots and private Nix/XDG state. For **lookup-cold**, start each arm with the exact runner closure already realised, a fresh VM directory, and empty private flake-fetch and evaluation caches. State which store inputs are seeded and keep network policy identical. For **lookup-warm**, prime each arm once, then boot fresh guests with the same populated caches. Report any first-use baseline with an absent runner separately, including its fetch or build time. Never clear a shared store, daemon cache, user cache, or host page cache.
- **Acceptance.** Run eight initial launches, one registration-off and one registration-on launch for each pair of template and cache condition. Hold host, revision, runner output, variant, probe, polling interval, and network mode fixed. Publish the individual lookup and end-to-end timings and any failures. Confirm that the baseline takes the build path, the registered arm invokes no evaluator, and both arms reach the expected guest readiness action. The initial pairs report observed timings. Take additional pairs only for a timing claim that needs confirmation or to diagnose a failure. If publishing a repeatable speedup, report the paired median and its spread, and require the saving to exceed both probe resolution and baseline variation. The separate VM root lifetime proof and negative controls still apply.
