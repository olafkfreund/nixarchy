{
  lib,
  stdenv,
  cmake,
  fetchFromGitHub,
  fetchurl,
  makeWrapper,
  pcre2,
  pipewire,
}:
let
  version = "1.5.0";
  transcribe = fetchFromGitHub {
    owner = "handy-computer";
    repo = "transcribe.cpp";
    tag = "v0.6.0";
    hash = "sha256-ExSBAUURQoSt5wpiyPzTqJWJgsoa3u36v8/FHhbw3nY=";
  };
  release =
    name: hash:
    fetchurl {
      url = "https://github.com/omacom/omarchy-dictation/releases/download/v${version}/${name}";
      sha256 = hash;
    };
in
# speech: what Omi hears with. out: the dictate program, which uses it.
stdenv.mkDerivation {
  pname = "omarchy-dictation";
  inherit version;
  outputs = [
    "out"
    "speech"
  ];

  src = fetchFromGitHub {
    owner = "omacom";
    repo = "omarchy-dictation";
    tag = "v${version}";
    hash = "sha256-/wk6Fj5T38DBeJIB3frAXefovies+otdhslENNw2qGU=";
  };

  nativeBuildInputs = [
    cmake
    makeWrapper
  ];
  buildInputs = [ pcre2 ];
  dontUseCmakeConfigure = true;

  buildPhase = ''
    runHook preBuild
    cp -r --no-preserve=mode ${transcribe} transcribe
    patch -d transcribe -p1 < transcribe.patch
    # One CPU module per processor generation; the fastest that runs is picked at start.
    cmake -S transcribe -B build \
      -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=$speech/lib/omarchy-speech -DCMAKE_INSTALL_LIBDIR=. \
      -DCMAKE_INSTALL_RPATH='$ORIGIN' \
      -DTRANSCRIBE_BUILD_SHARED=ON -DTRANSCRIBE_GGML_BACKEND_DL=ON -DGGML_CPU_ALL_VARIANTS=ON -DGGML_NATIVE=OFF \
      -DTRANSCRIBE_BUILD_TESTS=OFF -DTRANSCRIBE_BUILD_EXAMPLES=OFF
    cmake --build build -j $NIX_BUILD_CORES
    cmake --install build
    make CFLAGS=-march=x86-64-v2 \
      MODELS=$out/share/omarchy-dictation SPEECH=$speech/share/omarchy-speech \
      CPPFLAGS=-I$PWD/transcribe/include \
      LDFLAGS="-L$speech/lib/omarchy-speech -Wl,-rpath,$speech/lib/omarchy-speech"
    runHook postBuild
  '';

  doCheck = true;
  checkPhase = ''
    patchShebangs test.sh
    make test CFLAGS=-march=x86-64-v2
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 -t $speech/lib/omarchy-speech libomarchy-speech.so
    mkdir -p $speech/share/omarchy-speech $out/share/omarchy-dictation
    ln -s ${release "speech.gguf" "09af30cb4995c952050847aaff297518cf3a398f93b69eaa59ecb6cf3f1ab180"} $speech/share/omarchy-speech/speech.gguf
    ln -s ${
      fetchurl {
        url = "https://huggingface.co/handy-computer/silero-vad-v6.2-gguf/resolve/a9b2d61c20ae4ddf3644edb34969e8185a485448/silero-vad-v6.2-F32.gguf";
        sha256 = "0d871a800c420fdd5d1b17a3aea4296d1c39608f0ff4a9295eb76457eb1c88e6";
      }
    } $speech/share/omarchy-speech/silero-vad.gguf
    ln -s ${release "cleanup.bin" "006a99e1810b4a55d1e1444acc8af54e88f748cb3ed610db9b8ada2a5228a5e9"} $out/share/omarchy-dictation/cleanup.bin
    install -Dm755 -t $out/bin dictate dictation-clean
    wrapProgram $out/bin/dictate --suffix PATH : ${lib.makeBinPath [ pipewire ]}
    runHook postInstall
  '';

  meta = {
    description = "Omarchy's dictation, and the speech recognition its assistant hears with, on this machine only";
    homepage = "https://github.com/omacom/omarchy-dictation";
    license = with lib.licenses; [
      mit
      asl20
    ];
    mainProgram = "dictate";
    platforms = [ "x86_64-linux" ];
  };
}
