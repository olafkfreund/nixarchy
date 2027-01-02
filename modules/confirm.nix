# The system half of `nixarchy-apply --confirm-within` (#2513): the helper, and the check that keeps
# every other switch out while a change waits. switch-to-configuration runs it under its own lock.
# Why: docs/internals/modules/apps.md#an-apply-that-undoes-itself-2513
{
  config,
  lib,
  pkgs,
  ...
}:
let
  confirm = pkgs.callPackage ../pkgs/nixarchy-confirm.nix { };
in
{
  config = lib.mkIf config.programs.nixarchy.enable {
    environment.systemPackages = [ (lib.lowPrio confirm) ];
    system.preSwitchChecks.nixarchyConfirm = "${lib.getExe confirm} check";
  };
}
