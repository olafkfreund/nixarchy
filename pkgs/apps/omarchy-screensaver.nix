{
  lib,
  rustPlatform,
  fetchFromGitHub,
  nix-update,
  writeShellApplication,
}:
rustPlatform.buildRustPackage (finalAttrs: {
  pname = "omarchy-screensaver";
  version = "1.4.0";

  src = fetchFromGitHub {
    owner = "omacom";
    repo = "omarchy-screensaver";
    tag = "v${finalAttrs.version}";
    hash = "sha256-rgSVlB3vMW3pHi0Wzbx3Bo341daTPOnJHckej2FfO50=";
  };

  cargoHash = "sha256-RhsoX9qDRXP2jg+w6XP5eHXKdnAuc3e9d/W7HLWod+A=";

  # Arch's path, not bin/: the Omarchy package already ships an
  # omarchy-launch-screensaver script, and a second one collides in buildEnv.
  postInstall = ''
    install -Dm755 $out/bin/omarchy-launch-screensaver $out/lib/omarchy-screensaver/omarchy-screensaver
    rm -r $out/bin
  '';

  passthru.updateScript = writeShellApplication {
    name = "update-omarchy-screensaver";
    runtimeInputs = [ nix-update ];
    text = ''
      [ -f flake.nix ] || { echo "omarchy-screensaver: run from the repo root" >&2; exit 1; }
      nix-update --flake omarchy-screensaver
    '';
  };

  meta = {
    description = "Omarchy's native Wayland screensaver";
    homepage = "https://github.com/omacom/omarchy-screensaver";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
  };
})
