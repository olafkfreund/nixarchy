{
  lib,
  stdenv,
  buildGoModule,
  buildNpmPackage,
  fetchFromGitHub,
  pkg-config,
  webkitgtk_6_0,
  gtk4,
  wrapGAppsHook4,
  makeDesktopItem,
  copyDesktopItems,
  nix-update,
  writeShellApplication,
}:
let
  pname = "aether";
  version = "5.3.0";

  src = fetchFromGitHub {
    owner = "omacom";
    repo = "aether";
    tag = "v${version}";
    hash = "sha256-ns8j+jjY6L5KOPU69m/iLoc79dcXewNCq72X+Brgy+8=";
  };

  # The Svelte frontend, built on its own and handed to the Go build finished.
  #
  # Not `npmDeps` on the buildGoModule below, which is the obvious shape and
  # does not work: nativeBuildInputs reach the go-modules derivation too, so
  # npmConfigHook runs where there is no package-lock.json and the vendor
  # fetch dies with "ERROR: no dependencies were specified" -- a message about
  # npm, printed by a derivation that is fetching Go modules.
  #
  # Two derivations also means the npm tree is fetched once and cached, rather
  # than re-fetched whenever a Go dependency moves.
  #
  # Upstream's package-lock.json used to be out of sync with its package.json,
  # so `npm ci` refused and a corrected lock was carried here as a patch. It
  # came off at 4.29.9, which is what the note here always said would happen.
  # If it has to come back: Why: docs/internals/pkgs/patching.md#aethers-lockfile
  frontend = buildNpmPackage {
    pname = "${pname}-frontend";
    inherit version;
    src = "${src}/frontend";

    npmDepsHash = "sha256-1jf70fKDsMAwDS9FnYJiqV+utiXGXI3hZ9I80j+kmfg=";

    # `npm run build` writes dist/, which main.go embeds.
    installPhase = ''
      runHook preInstall
      cp -r dist $out
      runHook postInstall
    '';
  };
in
buildGoModule {
  inherit pname version src;

  # Sibling of pkgs/apps/omawrite.nix, omacalc.nix and omacut.nix: the fourth
  # of the applications Omarchy writes itself, none of which nixpkgs carries.
  # On by default through omarchyApps.enable.
  #
  # Unlike its three siblings this is not a shell script or a small Qt program:
  # a Go backend and a Svelte frontend compiled into one binary and rendered
  # through webkitgtk, so there are two dependency graphs to pin.

  vendorHash = "sha256-FBT/eo4CdJ0pAryEJXRpyFCpN8yYGv136ri+MAa9Si4=";

  nativeBuildInputs = [
    pkg-config
    copyDesktopItems
    wrapGAppsHook4
  ];

  buildInputs = [
    webkitgtk_6_0
    gtk4
  ];

  # Wails 3 is a Go library here, not a build tool: its command only generates
  # the TypeScript bindings, which upstream commits and its release job checks.
  subPackages = [ "." ];
  tags = [ "production" ];

  # A version switches on `aether upgrade`, which would replace the running
  # file; the second setting makes it name the system's update command instead.
  ldflags = [
    "-s"
    "-w"
    "-X aether/cli.Version=${version}"
    "-X aether/internal/update.packageUpdateCommand=omarchy-update"
  ];

  # main.go embeds frontend/dist, which upstream does not commit.
  preBuild = ''
    rm -rf frontend/dist
    cp -r ${frontend} frontend/dist
  '';
  # The module fetch runs preBuild too. It has no use for the frontend, and the
  # updater must be able to fetch modules while the frontend's hash is stale.
  overrideModAttrs = _: { preBuild = ""; };

  # The tests import golang.org/x/image/font, which vendor/ does not carry
  # because it is a test-only dependency.
  doCheck = false;

  # Aether 5 gates on `omarchy version` parsing as an Arch version. nixarchy's
  # edge prints edge-<date>-<sha>, which always tracks the newest upstream, so
  # it is accepted too; without this the app opens on "needs Omarchy 4.5".
  postPatch = ''
        substituteInPlace internal/omarchy/support.go \
          --replace-fail '	output = strings.TrimSpace(output)
    	minimum' '	output = strings.TrimSpace(output)
    	if regexp.MustCompile(`^edge-[0-9]{8}-[0-9a-f]+$`).MatchString(output) {
    		return SupportSupported
    	}
    	minimum'
  '';

  # The desktop item below names icon = "aether", which resolves to nothing
  # unless a file of that name is in the icon theme -- the entry would show a
  # generic placeholder in the launcher.
  postInstall = ''
    install -Dm644 assets/aether-icon-512.png \
      $out/share/icons/hicolor/512x512/apps/${pname}.png
  '';

  # The one failure this package can have that still exits 0.
  #
  # go:embed writes the embedded file's path into the binary, so a build that
  # embedded the real dist contains "frontend/dist/index.html". One that embedded
  # a placeholder does not: it starts and shows a white rectangle.
  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    # -r over bin/, not the binary by name: wrapGAppsHook4 has already run by
    # installCheck time, so $out/bin/${pname} is a wrapper script and the ELF is
    # the hidden .${pname}-wrapped beside it.
    grep -qra "frontend/dist/index.html" $out/bin || {
      echo "ERROR: the frontend was not embedded; the window would be blank"
      exit 1
    }

    [ "$($out/bin/${pname} --version)" = "${pname} ${version}" ]

    # Both version strings nixarchy prints must pass the Omarchy 4.5 gate.
    export HOME=$TMPDIR/home
    mkdir -p $HOME/.local/state/omarchy/current/theme $TMPDIR/stub
    printf 'background = "#000000"\n' > $HOME/.local/state/omarchy/current/theme/colors.toml
    for v in 4.6.1 edge-20261213-6d7e7ea; do
      printf '#!${stdenv.shell}\necho %s\n' "$v" > $TMPDIR/stub/omarchy
      chmod +x $TMPDIR/stub/omarchy
      out_text=$(PATH=$TMPDIR/stub:$PATH $out/bin/${pname} --current-theme 2>&1) || true
      case $out_text in
        "Current theme"*) ;;
        *)
          echo "ERROR: aether --current-theme with omarchy version '$v' printed:"
          echo "$out_text"
          exit 1
          ;;
      esac
    done
    runHook postInstallCheck
  '';

  # Upstream's Makefile writes one into ~/.local/share/applications at install
  # time. A package cannot do that, so it is built here -- the same thing
  # pkgs/apps/omacalc.nix does, for the same reason.
  desktopItems = [
    (makeDesktopItem {
      name = pname;
      exec = pname;
      icon = pname;
      desktopName = "Aether";
      comment = "Native Omarchy theming";
      categories = [
        "Utility"
        "Settings"
      ];
    })
  ];

  # nix-update only rewrites hashes it can reach as attributes: without this,
  # the frontend's npmDepsHash stayed at the old version's and the bump failed
  # the moment upstream's lockfile moved (4.31.1).
  passthru.frontend = frontend;

  passthru.updateScript = writeShellApplication {
    name = "update-aether";
    runtimeInputs = [ nix-update ];
    # --flake, and the guard, both of which its siblings have and this one was
    # written without.
    #
    # Without --flake, nix-update assumes a classic nixpkgs tree and imports
    # default.nix from the repository root. There is none here, so the nightly
    # update run died with "path '.../nixarchy/default.nix' does not exist" --
    # and the failure named default.nix, not aether, which is why it took
    # reading the invocation to see that this attribute alone was evaluated
    # with `isFlake false` while every sibling had `isFlake true`.
    #
    # The `-f flake.nix` line is the same guard omacalc, omacut, omawrite and
    # ttfx carry: run from anywhere else, nix-update's own error is about a
    # missing file rather than about where it was started.
    text = ''
      [ -f flake.nix ] || { echo "aether: run from the repo root" >&2; exit 1; }
      nix-update --flake aether --subpackage frontend
    '';
  };

  meta = {
    description = "Native Omarchy theming made easy";
    homepage = "https://github.com/omacom/aether";
    license = lib.licenses.mit;
    mainProgram = pname;
    platforms = lib.platforms.linux;
    broken = !stdenv.hostPlatform.isLinux;
  };
}
