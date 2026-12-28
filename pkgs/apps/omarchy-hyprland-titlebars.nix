{
  lib,
  fetchFromGitHub,
  cmake,
  ninja,
  mkHyprlandPlugin,
  nix-update,
  writeShellApplication,
}:
mkHyprlandPlugin (finalAttrs: {
  pluginName = "omarchy-hyprland-titlebars";
  # mkHyprlandPlugin sets pname in nixpkgs' file, so meta.position would point there;
  # update.yml's launch job and nix-update find this file by it (#1943).
  pos = __curPos;
  version = "0.7.6";

  src = fetchFromGitHub {
    owner = "omacom";
    repo = "omarchy-hyprland-titlebars";
    tag = "v${finalAttrs.version}";
    hash = "sha256-AhrjJKXjRiOwM3rAvzR4/WdQTy1dHrv8pMZYrDXa5LY=";
  };

  nativeBuildInputs = [
    cmake
    ninja
  ];

  # CMakeLists installs titlebars.so to lib/omarchy-hyprland-titlebars/, the
  # directory the tree's workspace-modes.lua is rewritten to load from.
  postInstall = ''
    install -Dm644 -t $out/share/licenses/omarchy-hyprland-titlebars \
      $src/LICENSE $src/LICENSE.MIT
  '';

  passthru.updateScript = writeShellApplication {
    name = "update-omarchy-hyprland-titlebars";
    runtimeInputs = [ nix-update ];
    text = ''
      [ -f flake.nix ] || { echo "omarchy-hyprland-titlebars: run from the repo root" >&2; exit 1; }
      nix-update --flake omarchy-hyprland-titlebars
    '';
  };

  meta = {
    description = "Titlebars for Omarchy's floating workspace mode, a Hyprland plugin";
    homepage = "https://github.com/omacom/omarchy-hyprland-titlebars";
    # A fork of hyprbars (BSD-3-Clause); Omarchy's changes are MIT.
    license = with lib.licenses; [
      bsd3
      mit
    ];
    platforms = lib.platforms.linux;
  };
})
