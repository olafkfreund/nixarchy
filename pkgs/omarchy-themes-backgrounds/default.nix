# The built-in themes' stills. Since Omarchy 4.6 they live in their own
# repository and ship as Arch's `omarchy-themes-backgrounds`, a hard `depends`
# of the `omarchy` package (omacom/omarchy-pkgs). Same layout as its PKGBUILD:
# `<theme>/<name>` installs to `share/omarchy/themes/<theme>/backgrounds/<name>`.
# Why: docs/internals/pkgs/patching.md#the-stock-themes-stills-are-their-own-package
{
  lib,
  stdenvNoCC,
  fetchFromGitHub,
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "omarchy-themes-backgrounds";
  version = "2026.12.01";

  src = fetchFromGitHub {
    owner = "omacom";
    repo = "omarchy-themes-backgrounds";
    tag = "v${finalAttrs.version}";
    hash = "sha256-L21F5bg6/A1Fjy1yEtdoakQRO3EXQ7zpgr0lPMR8LNg=";
  };

  dontConfigure = true;
  dontBuild = true;

  # `*/*` skips the dot-directories, as the PKGBUILD's glob does: .github holds
  # upstream's helper scripts.
  installPhase = ''
    runHook preInstall
    for still in */*; do
      install -Dm644 "$still" "$out/share/omarchy/themes/''${still%%/*}/backgrounds/''${still#*/}"
    done
    test -s "$out/share/omarchy/themes/tokyo-night/backgrounds/0-liftoff.webp"
    install -Dm644 LICENSE "$out/share/licenses/omarchy-themes-backgrounds/LICENSE"
    runHook postInstall
  '';

  meta = {
    description = "Background stills for the built-in Omarchy themes";
    homepage = "https://github.com/omacom/omarchy-themes-backgrounds";
    license = lib.licenses.mit;
    platforms = lib.platforms.all;
  };
})
