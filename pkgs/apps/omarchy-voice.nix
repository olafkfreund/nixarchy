{
  lib,
  stdenv,
  rustPlatform,
  fetchFromGitHub,
  fetchurl,
  runCommand,
}:
let
  version = "0.10.2";
  # Two builds on x86_64: the loader picks the AVX2 one where the processor has it.
  build =
    cpu:
    rustPlatform.buildRustPackage {
      pname = "omarchy-voice-ptts-${cpu}";
      inherit version;
      src = fetchFromGitHub {
        owner = "gradium-ai";
        repo = "xn-ptts";
        tag = "v${version}";
        hash = "sha256-5xtiGvTmUTjAqsST9jYkUxYuQ+xYdGhYYm58c5myc8E=";
      };
      cargoHash = "sha256-qXt8kIuOLB+qOeIwXBeZOqcVrQNz5IQDTDpH0L8mg3Q=";
      # Upstream's builds for the processor of the build machine only.
      postPatch = "rm .cargo/config.toml";
      env.RUSTFLAGS = "-C target-cpu=${cpu}";
      cargoBuildFlags = [
        "-p"
        "ptts-ffi"
      ];
      doCheck = false; # needs the models and a sound card
    };
  hf = "https://huggingface.co/gradium";
  model =
    name: hash:
    fetchurl {
      url = "${hf}/phonon-31m-en/resolve/a924866d9e6e2ad91fc3c797d3ef28587f021026/${name}";
      sha256 = hash;
    };
  voice =
    name: hash:
    fetchurl {
      url = "${hf}/phonon-voices/resolve/48cc4f312168a83651a71485b58640f09ad4bc36/voices/${name}.safetensors";
      sha256 = hash;
    };
in
# Not omarchy-voice: that is the package name of the older Voice app.
runCommand "omarchy-offline-voice-${version}"
  {
    nativeBuildInputs = [ stdenv.cc ];
    passthru = {
      generic = build "x86-64";
      v3 = build "x86-64-v3";
    };
    meta = {
      description = "Omarchy's offline English voice: a small model, two voices and the library that runs it";
      homepage = "https://github.com/gradium-ai/xn-ptts";
      license = lib.licenses.asl20;
      platforms = [ "x86_64-linux" ];
    };
  }
  ''
    lib=$out/lib/omarchy-voice
    share=$out/share/omarchy-voice
    mkdir -p $lib/glibc-hwcaps/x86-64-v3 $share/voices
    ln -s ${build "x86-64"}/lib/libptts_ffi.so $lib/libptts.so
    ln -s ${build "x86-64-v3"}/lib/libptts_ffi.so $lib/glibc-hwcaps/x86-64-v3/libptts.so
    # Opened by its full path; its RUNPATH is what lets the loader choose between the two.
    echo | $CC -shared -x c - -o $lib/libomarchy-voice.so \
      -Wl,--no-as-needed -L$lib -l:libptts.so -Wl,-rpath,$lib
    ln -s ${model "model.q8.gguf" "a7d9aad2cd6dc66473f24a08bc6d2939030ef4d751ef82349361fbef3272dbae"} $share/model.q8.gguf
    ln -s ${model "config.json" "b5d0f88353638370d94035b7d73d7d6577c0554d78f8d7ecfd40490aae39ae85"} $share/config.json
    ln -s ${model "tokenizer.json" "691a00068fa7b989f2f3e5ae5daa2d1a5bb319f2d5360deafcfb19a8bb6e7936"} $share/tokenizer.json
    ln -s ${voice "4SZHfMpw-p46Ywgs" "6b3da6e2d796a20c51af892c482bd6509fb88267a221aff83c870843dee2a123"} $share/voices/woman.safetensors
    ln -s ${voice "LMDIYE0Oa377Qh6Z" "45c582673cb20edb04ddcca2b5a8865ddfb0a82599efadb269021e87d20fbdd4"} $share/voices/man.safetensors
  ''
