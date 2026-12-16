# Bare sleeps each VM check may still hold: `machine.sleep(` or `time.sleep(`
# with no `# why:` on its line or the line above (#2300). checks.sleep-reasons
# fails above a count and below it, so lower the number when a sleep gains a
# reason or becomes a wait. A file not listed may hold none.
{
  "boot-diagnostics.py" = 1;
  "boot-hang-detect.nix" = 1;
  "coexist.nix" = 5;
  "greetd.nix" = 9;
  "greeter-theme.nix" = 2;
  "input-methods.nix" = 4;
  "install-encrypted.nix" = 3;
  "install-iso-net.nix" = 6;
  "install-matrix.py" = 7;
  "install-stock-iso.nix" = 2;
  "install.nix" = 2;
  "installer-answers.nix" = 2;
  "installer-disk-identity.nix" = 1;
  "installer-store-space.nix" = 1;
  "installer-wizard.nix" = 1;
  "keyboard-boot.nix" = 6;
  "microvm-agent-forwarding.py" = 5;
  "microvm-commands.py" = 1;
  "microvm-secrets.py" = 1;
  "microvm_mcp.py" = 1;
  "plugin.nix" = 2;
  "readiness.py" = 0;
  "remove-fingerprint-vm.nix" = 1;
  "session.nix" = 0;
  "stall-watch.nix" = 1;
  "superwhisper-bridge.nix" = 4;
  "update-launch-fixture.py" = 2;
  "update-launch-vm.nix" = 4;
  "vm-cleanup.py" = 2;
  "vm-image.nix" = 8;
}
