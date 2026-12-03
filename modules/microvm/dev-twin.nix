{
  homeManagerModule,
  portableModules,
  exclude ? [ ],
}:
let
  unknown = builtins.filter (name: !(builtins.hasAttr name portableModules)) exclude;
in
if unknown != [ ] then
  throw "dev-twin: unknown portable module exclusions: ${builtins.concatStringsSep ", " unknown}"
else
  { lib, ... }:
  {
    imports = [ homeManagerModule ];
    home-manager.users.dev.imports = builtins.attrValues (builtins.removeAttrs portableModules exclude);
    # Activation registers a root through the guest Nix daemon.
    microvm.writableStoreOverlay = lib.mkDefault "/nix/.rw-store";
  }
