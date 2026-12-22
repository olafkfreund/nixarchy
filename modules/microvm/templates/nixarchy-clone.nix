# The `nixarchy-clone` template: a clean nixarchy desktop, signed in as the
# owner, with every plugin nixarchy ships turned on (#2369, #2377). The host
# copies only the owner's logins for each launch; ../clone-home.nix puts them
# under dev's home and in dev's keyring.
{
  imports = [
    ./nixarchy-desktop.nix
    ../clone-home.nix
  ];

  # The switches of the plugins that are off without them. nixarchy's own
  # first-login hook then turns on everything in `defaultPluginSet`;
  # tests/microvm-clone-home.nix fails when a new one is gated off here.
  programs.nixarchy = {
    menu.default = "nixarchy";
    services = {
      boxes.enable = true;
      devenv.enable = true;
    };
  };

  virtualisation.podman.enable = true;

  home-manager.users.dev = {
    # Its defaults leave out the owner's WhatsApp link and other machines.
    services.nixi.companion.enable = true;
    xdg.configFile."omarchy/hooks/post-boot.d/clone-browser" = {
      executable = true;
      text = ''
        #!/usr/bin/env bash
        if [ -e /run/nixarchy-clone/bin/google-chrome-stable ]; then exec omarchy-default-browser chrome; fi
      '';
    };
  };
}
