{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  makeWrapper,
  alsa-lib,
  fontconfig,
  libva,
  libx11,
  libxcb,
  libxcursor,
  libxi,
  libxkbcommon,
  openssl,
  pipewire,
  vulkan-loader,
  wayland,
  wireplumber,
  wl-clipboard,
  wtype,
}:
stdenv.mkDerivation {
  pname = "hex-dictation";
  version = "3.9.1";
  src = fetchurl {
    url = "https://anoma.ly/release/hex/files/c954afdfa9cc596fe56c4b8cd4f7c48a72544ff62c453c1ab85669a2d8a5889e/hex";
    sha256 = "c954afdfa9cc596fe56c4b8cd4f7c48a72544ff62c453c1ab85669a2d8a5889e";
  };
  dontUnpack = true;
  dontStrip = true;
  nativeBuildInputs = [
    autoPatchelfHook
    makeWrapper
  ];
  buildInputs = [
    alsa-lib
    libxkbcommon
    openssl
    (lib.getLib stdenv.cc.cc)
    vulkan-loader
  ];
  # Opened by name at run time, so autoPatchelf cannot see them.
  runtimeDependencies = [
    fontconfig
    libva
    pipewire
    wayland
    libx11
    libxcursor
    libxi
    libxcb
  ];
  installPhase = ''
    install -Dm755 $src $out/bin/hex
    wrapProgram $out/bin/hex --suffix PATH : ${
      lib.makeBinPath [
        wireplumber
        wl-clipboard
        wtype
      ]
    }
  '';
  meta = {
    description = "Hex voice dictation by Anomaly: hold a key, speak, and it types";
    homepage = "https://github.com/anomalyco/hex";
    license = lib.licenses.mit;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "hex";
    platforms = [ "x86_64-linux" ];
  };
}
