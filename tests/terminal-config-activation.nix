{ inputs, pkgs }:
let
  inherit (pkgs) lib;
  defaults = {
    "kitty/kitty.conf" = "include ~/.config/omarchy/runtime/kitty.conf\n";
    "foot/foot.ini" = "[main]\ninclude=~/.config/omarchy/runtime/foot.ini\n";
    "ghostty/config" = "config-file = ~/.config/omarchy/runtime/ghostty.conf\n";
  };
  terminals = [
    pkgs.kitty
    pkgs.foot
    pkgs.ghostty
  ];
  recoverySection = builtins.elemAt (lib.splitString "### Recover a Home Manager terminal link" (builtins.readFile ../docs/manual/plugins.md)) 1;
  recoveryBlock = builtins.head (
    lib.splitString "\n```" (builtins.elemAt (lib.splitString "```bash\n" recoverySection) 1)
  );
  guest = placement: enabled: managed: {
    imports = [
      inputs.home-manager.nixosModules.home-manager
      inputs.nixarchy-omatheme.nixosModules.default
    ];
    users.users.tester.isNormalUser = true;
    programs.nixarchyThemeEngine = {
      enable = true;
      user = "tester";
      managePlugin = false;
      targets = {
        kitty = enabled;
        foot = enabled;
        ghostty = enabled;
      };
    };

    # Start the real service from the driver once the guest user exists.
    systemd.services.home-manager-tester.wantedBy = lib.mkForce [ ];
    environment.systemPackages = lib.optionals (placement == "system") terminals;
    environment.etc = lib.optionalAttrs managed { "terminal-recovery.sh".text = recoveryBlock; };
    home-manager = {
      backupFileExtension = lib.mkIf managed "backup";
      useGlobalPkgs = true;
      useUserPackages = true;
      users.tester = {
        home = {
          stateVersion = "25.05";
          packages = lib.optionals (placement == "home") terminals;
          activation.observeTerminalLinks = lib.mkIf managed {
            after = [ "linkGeneration" ];
            before = [ "nixarchyThemeEngineTerminals" ];
            data = ''
              for path in ${lib.concatStringsSep " " (builtins.attrNames defaults)}; do
                config="$HOME/.config/$path"
                before="$HOME/before/$path"
                mkdir -p "$(dirname "$before")"
                test -L "$config"
                stat -c '%d:%i' "$config" > "$before.id"
                readlink "$config" > "$before.link"
                cat "$config" > "$before.bytes"
              done
            '';
          };
        };
        xdg.configFile = lib.optionalAttrs managed (
          lib.mapAttrs (path: _: {
            text = "# managed ${path}\n";
          }) defaults
        );
      };
    };
  };
in
pkgs.testers.runNixOSTest {
  name = "terminal-config-activation";
  nodes = {
    managed = guest "system" true true;
    systempkgs = guest "system" true false;
    homepkgs = guest "home" true false;
    missing = guest "none" true false;
    disabled = guest "system" false false;
    neither = guest "none" false false;
  };
  testScript = ''
    defaults = ${builtins.toJSON defaults}
    home = "/home/tester"
    service = "systemctl restart home-manager-tester.service"

    managed.wait_for_unit("multi-user.target")
    managed.succeed(service)
    for path in defaults:
        before = f"{home}/before/{path}"
        evidence = managed.succeed(f"cat {before}.id {before}.link {before}.bytes")
        print(f"linkGeneration created {path}:\n{evidence}", flush=True)
    for path in defaults:
        config = f"{home}/.config/{path}"
        before = f"{home}/before/{path}"
        kind = managed.succeed(f"stat -c %F {config}").strip()
        assert kind == "symbolic link", f"{path}: linkGeneration symlink became {kind}"
        managed.succeed(
            f"stat -c '%d:%i' {config} | cmp - {before}.id",
            f"readlink {config} | cmp - {before}.link",
            f"cmp {config} {before}.bytes",
        )
    with subtest("Recover a replaced Kitty config without losing either copy of the user's edits"):
        config = f"{home}/.config/kitty/kitty.conf"
        recover = "su tester -c 'bash /etc/terminal-recovery.sh'"
        destination = managed.succeed(f"readlink {config}")
        for dangling in (False, True):
            if dangling:
                managed.succeed(f"su tester -c 'ln -sfn missing-target {config}'",
                                f"test ! -e {config}")
            identity = managed.succeed(f"stat -c '%d:%i' {config} && readlink {config}")
            managed.fail(recover)
            assert managed.succeed(f"stat -c '%d:%i' {config} && readlink {config}") == identity

        managed.succeed(f"su tester -c 'rm -- {config} && echo local-edit > {config}"
                        f" && echo previous-edit > {config}.backup'")
        managed.fail(service)
        journal = managed.succeed("journalctl -b -u home-manager-tester.service -o cat")
        diagnostic = f"Existing file '{config}.backup' would be clobbered by backing up '{config}'"
        assert diagnostic in journal, journal

        saved = managed.succeed(recover).strip()
        managed.succeed(f"test ! -e {config} && test ! -L {config}")
        managed.succeed(service)
        assert managed.succeed(f"readlink {config}") == destination
        assert managed.succeed(f"cat {config}") == "# managed kitty/kitty.conf\n"
        assert managed.succeed(f"cat {saved}") == "local-edit\n"
        assert managed.succeed(f"cat {config}.backup") == "previous-edit\n"
    managed.shutdown()

    for machine in (systempkgs, homepkgs, missing, disabled, neither):
        machine.wait_for_unit("multi-user.target")
        for path in defaults:
            config = f"{home}/.config/{path}"
            machine.succeed(f"test ! -e {config} && test ! -L {config}")
        machine.succeed(service)
        if machine in (systempkgs, homepkgs):
            for path, expected in defaults.items():
                config = f"{home}/.config/{path}"
                machine.succeed(
                    f"test -f {config} && test ! -L {config}",
                    f"stat -c '%d:%i' {config} > {config}.id",
                )
                assert machine.succeed(f"cat {config}") == expected, config
            machine.succeed(service)
            for path, expected in defaults.items():
                config = f"{home}/.config/{path}"
                machine.succeed(f"stat -c '%d:%i' {config} | cmp - {config}.id")
                assert machine.succeed(f"cat {config}") == expected, config
        else:
            for path in defaults:
                config = f"{home}/.config/{path}"
                machine.succeed(f"test ! -e {config} && test ! -L {config}")

        if machine == systempkgs:
            for path in defaults:
                config = f"{home}/.config/{path}"
                machine.succeed(f"printf 'local edits to {path}\\n' > {config}",
                                f"cp {config} {config}.bytes")
            machine.succeed(service)
            for path in defaults:
                config = f"{home}/.config/{path}"
                machine.succeed(f"test -f {config} && test ! -L {config}",
                                f"cmp {config} {config}.bytes",
                                f"stat -c '%d:%i' {config} | cmp - {config}.id",
                                f"su tester -c 'ln -sf missing-target {config}'")
            machine.succeed(service)
            for path in defaults:
                config = f"{home}/.config/{path}"
                machine.succeed(f"test ! -e {config} && test -L {config}",
                                f'test "$(readlink {config})" = missing-target')
        machine.shutdown()
  '';
}
