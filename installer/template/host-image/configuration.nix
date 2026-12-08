# Your machine. Everything Omarchy needs is in nixarchy's host module; this
# file holds what first boot asked you, and whatever you add later.
#
# Edit, then run `nh os switch`.
{ lib, ... }:
let
  # Written by first boot. Empty in the published image, which is what makes
  # it an image: no account, no password, nothing of anyone's in it.
  account = import ./account.nix;
in
{
  # The tty1 wizard that creates the account, and the login screen held back
  # until it has. Runs once: it leaves /var/lib/nixarchy/provisioned behind.
  programs.nixarchy.firstboot.enable = true;

  # No way to a root shell before an account exists: the boot menu cannot edit
  # the kernel command line, and a failed boot does not offer emergency mode
  # (root is locked anyway, so sulogin would refuse).
  boot.loader.systemd-boot.editor = false;
  systemd.enableEmergencyMode = false;

  # Nothing listens on 22, so the image carries no SSH host keys. Turn it on
  # here and the switch that does generates this machine's own.
  services.openssh.enable = false;

  time.timeZone = lib.mkIf (account ? timezone) account.timezone;
  console.keyMap = lib.mkIf (account ? keymap) account.keymap;
  services.xserver.xkb = {
    layout = lib.mkIf (account ? xkblayout) account.xkblayout;
    variant = lib.mkIf (account ? xkbvariant) account.xkbvariant;
  };

  # Most of what the Install menu offers is unfree. nixarchy defaults this on
  # already; it is repeated here because it is your file, and a licence policy
  # you cannot see is one you cannot change. Set it false for nixpkgs' own.
  nixpkgs.config.allowUnfree = true;

  # The password is NOT here: first boot writes its hash to
  # /var/lib/nixarchy/password.hash, outside this git repository, and
  # nixarchy's host module points the account at that file.
}
