{
  lib,
  stdenvNoCC,
  fetchFromGitHub,
  androidenv,
  jdk17_headless,
  runtimeShell,
}:
let
  # Throws nixpkgs' own license refusal unless the machine set
  # nixpkgs.config.android_sdk.accept_license (#2351). nixarchy never sets it.
  sdk =
    (androidenv.composeAndroidPackages {
      platformVersions = [ "35" ];
      buildToolsVersions = [ "35.0.0" ];
      includeEmulator = false;
      includeSystemImages = false;
      includeNDK = false;
    }).androidsdk;
  root = "${sdk}/libexec/android-sdk";
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "omarchy-android-control";
  version = "0-unstable-2026-12-14";

  src = fetchFromGitHub {
    owner = "omacom";
    repo = "omarchy-android-control";
    rev = "2ba3aacf132b0e6f411165a940f21a2ba997d45a";
    hash = "sha256-q+E8827hVbq5gqLyp3ybBeMpC2qawBbjVi4Iqp530uI=";
  };

  nativeBuildInputs = [ jdk17_headless ];

  # Upstream's own build, with the two jars its bin/fetch-sdk pins by hash; nixpkgs' are the same bytes.
  buildPhase = ''
    runHook preBuild
    patchShebangs bin/build
    bin/build ${root}/platforms/android-35/android.jar ${root}/build-tools/35.0.0/lib/d8.jar
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm444 build/omarchy-android-control.dex $out/share/omarchy-android-control/omarchy-android-control.dex
    # A command for the installed-state probe: a dex is not one (#2351).
    mkdir -p $out/bin
    printf '#!%s\necho %s\n' ${runtimeShell} $out/share/omarchy-android-control/omarchy-android-control.dex > $out/bin/omarchy-android-control
    chmod 755 $out/bin/omarchy-android-control
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    dex=$out/share/omarchy-android-control/omarchy-android-control.dex
    [ "$(head -c 3 "$dex")" = dex ]
    grep -q 'Lorg/omarchy/phone/Server;' "$dex"
    [ "$($out/bin/omarchy-android-control)" = "$dex" ]
  '';

  meta = {
    description = "The server Omarchy's Phone runs on an Android phone, built from source";
    homepage = "https://github.com/omacom/omarchy-android-control";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
    mainProgram = "omarchy-android-control";
  };
})
