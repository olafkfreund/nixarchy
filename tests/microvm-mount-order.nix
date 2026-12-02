# Check both guest configurations without booting a VM.
{
  pkgs,
  reference,
  disposable,
}:
let
  inherit (pkgs) lib;
  host = reference.extendModules {
    modules = [
      {
        programs.nixarchy.services.microvm = {
          enable = true;
          machines.shared = {
            template = "shell";
            shares = [
              {
                source = "/srv/project";
                mountPoint = "/srv/share";
                tag = "project-data";
              }
            ];
          };
        };
      }
    ];
  };
  permanent = host.config.microvm.vms.shared.config.config;
  slotMounts = map (n: "/mnt/.work/${toString n}") (lib.range 0 3);
  slotUnits = map (n: "mnt-.work-${toString n}.mount") (lib.range 0 3);
  checkGuest =
    name: cfg: lowers: units:
    let
      svc = cfg.systemd.services.nixarchy-work-mounts;
    in
    assert lib.assertMsg (
      svc.wantedBy == [ "local-fs.target" ]
      && !(builtins.elem "local-fs.target" svc.requiredBy)
      && builtins.elem "local-fs.target" svc.before
      && svc.unitConfig.DefaultDependencies == false
      && builtins.elem "umount.target" svc.before
      && builtins.elem "umount.target" svc.conflicts
    ) "${name}: work mounts must run as an optional local-fs service and stop before unmount";
    assert lib.assertMsg (lib.all (
      unit: builtins.elem unit svc.wants && builtins.elem unit svc.after
    ) units) "${name}: work mounts must pull in and wait for each optional lower";
    assert lib.assertMsg (lib.all (
      lower:
      let
        fs = cfg.fileSystems.${lower};
      in
      fs.fsType == "virtiofs"
      && builtins.elem "nofail" fs.options
      && builtins.elem "defaults" fs.options
      && builtins.elem "x-systemd.after=systemd-modules-load.service" fs.options
    ) lowers) "${name}: lower mounts must merge nofail with upstream virtiofs options";
    true;
in
assert lib.assertMsg (
  disposable.systemd.services.nixarchy-work-mounts.unitConfig.RequiresMountsFor == [ "/mnt/host" ]
) "disposable: only the manifest mount may be required";
assert checkGuest "disposable" disposable slotMounts slotUnits;
assert checkGuest "permanent" permanent
  [ "/mnt/.share/project-data" ]
  [ "mnt-.share-project\\x2ddata.mount" ];
assert lib.assertMsg
  (builtins.elem "home.mount" disposable.systemd.services.nixarchy-work-mounts.after)
  "disposable: work mounts must wait for the template's home volume";
pkgs.runCommand "nixarchy-microvm-mount-order" { } "touch $out"
