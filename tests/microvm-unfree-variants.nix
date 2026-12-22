# `probesUnfree` in data/microvm-templates.nix marks exactly the templates unfree changes (#2387).
# Evaluation only: runners are compared by drvPath and never built.
{
  inputs,
  pkgs,
  lib,
  mkMicrovmSystem,
}:
let
  inherit (pkgs.stdenv.hostPlatform) system;
  templates = import ../data/microvm-templates.nix;
  drvOf = p: builtins.unsafeDiscardStringContext p.drvPath;
  guest =
    name: modules:
    mkMicrovmSystem inputs {
      inherit system;
      template = templates.${name}.module;
      modules = [ ../modules/microvm/work-slots.nix ] ++ modules;
    };
  # Each is a whole desktop evaluation, and its guest allows unfree already.
  desktops = [
    "nixarchy-desktop"
    "nixarchy-clone"
  ];
  marked = name: templates.${name}.probesUnfree or false;
  wrong =
    lib.filter (
      name:
      let
        runner = modules: drvOf (guest name modules).config.microvm.declaredRunner;
        # What modules/apps.nix gives the second runner.
        differs = runner [ ] != runner [ { nixpkgs.config.allowUnfreePredicate = _: true; } ];
      in
      differs != marked name
    ) (lib.subtractLists desktops (lib.attrNames templates))
    ++ lib.filter marked desktops;
in
assert lib.assertMsg (
  wrong == [ ]
) "data/microvm-templates.nix: `probesUnfree` is missing or wrong for ${toString wrong}";
assert lib.assertMsg (lib.all (
  t: (guest t [ ]).config.nixpkgs.config.allowUnfree or false
) desktops) "a desktop template's guest no longer allows unfree, so compare its runners too";
pkgs.runCommand "nixarchy-microvm-unfree-variants" { } "touch $out"
