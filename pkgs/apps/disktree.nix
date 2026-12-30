{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  gcc-unwrapped,
  wayland,
  libxkbcommon,
  libxcb,
  libglvnd,
  vulkan-loader,
  fontconfig,
  jq,
}:
let
  sources = {
    x86_64-linux = {
      arch = "x86_64";
      hash = "sha256-9eTnT3qKyQlz3BJBi/8GSIAykLkPWzGo1SMxXiGyP0g=";
    };
    aarch64-linux = {
      arch = "aarch64";
      hash = "sha256-bKefQLhpFOqS2XGE8XmtwKJJDhThj/B69dXo5EXFmrc=";
    };
  };
  source = sources.${stdenv.hostPlatform.system};
in
stdenv.mkDerivation (finalAttrs: {
  pname = "disktree";
  version = "1.6.0";

  src = fetchurl {
    url = "https://github.com/tobi/disktree/releases/download/v${finalAttrs.version}/disktree-${finalAttrs.version}-${source.arch}-linux.tar.gz";
    inherit (source) hash;
  };

  nativeBuildInputs = [
    autoPatchelfHook
    jq
  ];

  dontConfigure = true;
  dontBuild = true;

  buildInputs = [
    gcc-unwrapped.lib
    wayland
    libxkbcommon
    libxcb
    libglvnd
  ];

  # gpui dlopens its windowing and GPU libraries, which autoPatchelf cannot see
  # in the ELF's NEEDED list; runtimeDependencies puts them on the RUNPATH.
  runtimeDependencies = [
    wayland
    libxkbcommon
    libxcb
    libglvnd
    vulkan-loader
    fontconfig.lib
  ];

  installPhase = ''
    runHook preInstall

    install -Dm755 disktree $out/bin/disktree
    install -Dm644 disktree.svg \
      $out/share/icons/hicolor/scalable/apps/disktree.svg
    install -Dm644 LICENSE $out/share/licenses/disktree/LICENSE
    mkdir -p $out/share/applications
    sed -e "s|@BINDIR@|$out/bin|g" -e "s|@VERSION@|${finalAttrs.version}|g" \
      disktree.desktop.in > $out/share/applications/disktree.desktop

    runHook postInstall
  '';

  # The SSH scanners are appended to the program: the files, a JSON index with
  # absolute offsets, its length, a marker. strip and patchelf drop them, so
  # they go back on after both.
  dontAutoPatchelf = true;
  postFixup = ''
    autoPatchelf -- $out
    bin=$out/bin/disktree
    size=$(stat -c %s disktree)
    len=$(tail -c 24 disktree | od -An -tu8 -N8 | tr -d ' ')
    index=$(tail -c $((len + 24)) disktree | head -c "$len")
    base=$(jq .base_length <<< "$index")
    moved=$(jq -cj --argjson by $(($(stat -c %s "$bin") - base)) \
      '.base_length += $by | .entries[].offset += $by' <<< "$index")
    [ "''${#moved}" = "$len" ] || { echo "disktree: the scanner index changed length" >&2; exit 1; }
    {
      tail -c +$((base + 1)) disktree | head -c $((size - len - 24 - base))
      printf %s "$moved"
      tail -c 24 disktree
    } >> "$bin"
  '';

  doInstallCheck = stdenv.buildPlatform.canExecute stdenv.hostPlatform;
  installCheckPhase = ''
    runHook preInstallCheck
    for arch in x86_64 aarch64; do
      HOME=$TMPDIR $out/bin/disktree extract-scanner "$arch" "$TMPDIR/scanner-$arch"
    done
    runHook postInstallCheck
  '';

  # Not nix-update: it cannot rewrite a per-architecture hash. To bump, change
  # version and both hashes above (the sha256s are in the AUR PKGBUILD
  # disktree-bin, as `nix hash convert --hash-algo sha256 --to sri <hex>`).
  meta = {
    description = "Disk usage explorer";
    homepage = "https://github.com/tobi/disktree";
    license = lib.licenses.mit;
    platforms = builtins.attrNames sources;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "disktree";
  };
})
