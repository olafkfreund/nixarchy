{
  lib,
  stdenvNoCC,
  fetchFromGitHub,
  fetchurl,
  jdk17_headless,
  nix-update,
  writeShellApplication,
}:
let
  # Upstream's bin/fetch-sdk takes these from Google's SDK, whose licence
  # restricts redistribution. Maven Central and Google's Maven have both under
  # open licences. Build inputs only: neither may reach the output's closure.
  androidJar = fetchurl {
    # Google's mirror of Maven Central: repo1 answers CI with 429 at times (#2281).
    urls = [
      "https://repo1.maven.org/maven2/org/robolectric/android-all/15-robolectric-12650502/android-all-15-robolectric-12650502.jar"
      "https://maven-central.storage-download.googleapis.com/maven2/org/robolectric/android-all/15-robolectric-12650502/android-all-15-robolectric-12650502.jar"
    ];
    hash = "sha256-bAZwRU9vzunxsXqjk+gdcb8m5+aufFd37TkksGIZHVs=";
  };
  d8Jar = fetchurl {
    url = "https://dl.google.com/android/maven2/com/android/tools/r8/8.7.18/r8-8.7.18.jar";
    hash = "sha256-WDZvdwZyB8OaF9Rp3nsFcB0odyEqnFUgG8sK9D5Z6QM=";
  };
in
# The server `omarchy phone` pushes to an Android phone over adb. It runs on the
# phone, so there is no program here: one dex file, read by device.py (#2351).
stdenvNoCC.mkDerivation {
  pname = "omarchy-android-control";
  # No releases upstream, so the branch is what is followed.
  version = "0-unstable-2026-12-14";

  src = fetchFromGitHub {
    owner = "omacom";
    repo = "omarchy-android-control";
    rev = "2ba3aacf132b0e6f411165a940f21a2ba997d45a";
    hash = "sha256-q+E8827hVbq5gqLyp3ybBeMpC2qawBbjVi4Iqp530uI=";
  };

  nativeBuildInputs = [ jdk17_headless ];

  # bin/build checks its own output: a dex, holding the class the client starts.
  buildPhase = ''
    runHook preBuild
    bash bin/build ${androidJar} ${d8Jar}
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm644 -t $out/share/omarchy-android-control build/omarchy-android-control.dex
    install -Dm644 -t $out/share/licenses/omarchy-android-control LICENSE
    runHook postInstall
  '';

  disallowedReferences = [
    androidJar
    d8Jar
  ];

  passthru.updateScript = writeShellApplication {
    name = "update-omarchy-android-control";
    runtimeInputs = [ nix-update ];
    text = ''
      [ -f flake.nix ] || { echo "omarchy-android-control: run from the repo root" >&2; exit 1; }
      nix-update --flake --version=branch omarchy-android-control
    '';
  };

  meta = {
    description = "Server that lets `omarchy phone` see and operate an Android phone over adb";
    homepage = "https://github.com/omacom/omarchy-android-control";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
  };
}
