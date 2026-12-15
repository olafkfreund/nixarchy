# Adding nixarchy.overlays.default to nixpkgs.overlays (the opt-in in
# docs/manual/configuration.md, #2252) must change no built derivation: the
# manual promises users exactly this. Same tree, so drvPaths compare (CLAUDE.md §5).
{
  inputs,
  pkgs,
  reference,
}:
let
  inherit (pkgs) lib;
  optIn = reference.extendModules {
    modules = [ { nixpkgs.overlays = [ inputs.self.overlays.default ]; } ];
  };
  drv = c: {
    toplevel = builtins.unsafeDiscardStringContext c.system.build.toplevel.drvPath;
    home = builtins.unsafeDiscardStringContext c.home-manager.users.omarchy.home.activationPackage.drvPath;
  };
  before = drv reference.config;
  after = drv optIn.config;
  base = reference.pkgs;
  # The first two can only hold while the overlay replaces nothing nixpkgs has; this says why when they fail.
  replaced = builtins.filter (n: base ? ${n}) (
    builtins.attrNames (inputs.self.overlays.default base base)
  );
in
assert lib.assertMsg (replaced == [ ])
  "nixarchy.overlays.default replaces nixpkgs attributes, so the opt-in changes them too: ${lib.concatStringsSep " " replaced}";
assert lib.assertMsg (
  before.toplevel == after.toplevel
) "the opt-in changes the system toplevel: ${before.toplevel} -> ${after.toplevel}";
assert lib.assertMsg (
  before.home == after.home
) "the opt-in changes the Home Manager activation package: ${before.home} -> ${after.home}";
pkgs.runCommand "nixarchy-overlay-opt-in" { } ''
  echo "opt-in leaves the system toplevel and Home Manager activation unchanged" > $out
''
