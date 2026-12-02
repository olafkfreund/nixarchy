---
status: approved
issue: 2059
intent: intent/2026-12-02-2059-tcg-serial-login.md
---

# Spec — Allow the disposable TCG serial device to arrive late

## Design

Factor the identical disposable TCG runner settings used by both package enumerations in `flake.nix` into one shared MicroVM module. Preserve the current CPU and QEMU options. Only for a disposable x86 runner with its QEMU serial console enabled, add a systemd drop-in for `dev-ttyS0.device` via `systemd.units` using `overrideStrategy = "asDropin"`. The drop-in sets `JobRunningTimeoutSec=180s`. That setting was sufficient in the live disposable probe after measuring the delayed device announcement.

Apply the module to both disposable package enumerations. Leave KVM variants, permanent deployments, serial-console-disabled configurations, and other architectures on their existing device policy. Keep the existing `dev` login and normal CLI lifecycle.

Update the runner checks that currently assume KVM and TCG use identical system closures. Assert that the intended TCG guest contains the exact drop-in and the other covered configurations lack it. Retain the existing machine, console and capability checks; differences are limited to the documented TCG settings and the serial drop-in.

## Alternatives rejected

A manager-wide device timeout would affect unrelated boot devices. A custom getty or retry service would replace the existing login path. Extending the harness timeout alone did not recover the serial getty.

## Risks

A wait of 180 seconds is measured from the device job. A missing device must still time out. Other architectures can use a different serial device and must bypass the x86-specific setting.

## Verification

Keep the stock TCG red transcript showing a ttyS0 timeout, failed getty dependency and a completed multi-user boot. Prove the packaged runner assertion fails without the drop-in. Verify a real `dev` login on the packaged TCG variant, preserve an unchanged KVM login control, and repeat the actual #2027 TCG acceptance when the fix is integrated.
