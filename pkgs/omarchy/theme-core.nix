# Quattro's compiled theme engine, `omarchy-theme-core` (#2432). The scripts
# omarchy-theme-* are wrappers around it.
{
  lib,
  buildGoModule,
  coreutils,
  runtimeShell,
  src,
  version,
}:
buildGoModule {
  pname = "omarchy-theme-core";
  inherit version src;

  # The whole tree, not only cmd/: the Go tests compare against themes/ and default/.
  modRoot = "cmd/omarchy-theme";
  vendorHash = null;
  env.CGO_ENABLED = 0;
  ldflags = [
    "-s"
    "-w"
  ];

  # Every edit is --replace-fail: one whose text is gone must stop the build.
  postPatch = ''
    # A slow machine's shell gets the time OMARCHY_SHELL_IPC_TIMEOUT allows it, not 2 s.
    substituteInPlace cmd/omarchy-theme/set.go \
      --replace-fail 'func shellIPCContext(ctx context.Context, args ...string) bool {
    	ctx, cancel := context.WithTimeout(ctx, 2*time.Second)' \
    'func shellIPCTimeout() time.Duration {
    	if d, err := time.ParseDuration(os.Getenv("OMARCHY_SHELL_IPC_TIMEOUT")); err == nil && d > 0 {
    		return d + time.Second
    	}
    	return 2 * time.Second
    }

    func shellIPCContext(ctx context.Context, args ...string) bool {
    	ctx, cancel := context.WithTimeout(ctx, shellIPCTimeout())' \
      --replace-fail '	"omarchy-theme-set-obsidian",' '	"omarchy-theme-set-obsidian",
    	"omarchy-theme-set-zed",'

    # An icon theme the person chose stays; only the stock ones follow the theme.
    substituteInPlace cmd/omarchy-theme/apps.go \
      --replace-fail '	setIfChanged("icon-theme", "Adwaita")' \
    '	iconOut, _ := exec.Command("gsettings", "get", "org.gnome.desktop.interface", "icon-theme").Output()
    	icon := strings.Trim(strings.TrimSpace(string(iconOut)), "\x27")
    	if icon == "" || icon == "Adwaita" || icon == "hicolor" || strings.HasPrefix(icon, "Yaru") {
    		setIfChanged("icon-theme", "Adwaita")
    	}'

    substituteInPlace cmd/omarchy-theme/theme_test.go \
      --replace-fail /bin/sleep ${coreutils}/bin/sleep \
      --replace-fail /bin/rm ${coreutils}/bin/rm \
      --replace-fail '#!/bin/bash' '#!${runtimeShell}'
    patchShebangs bin/omarchy-hook
    cp ${./theme-core_test.go} cmd/omarchy-theme/nixarchy_test.go
  '';

  postInstall = ''
    mv $out/bin/omarchy-theme $out/bin/omarchy-theme-core
  '';

  meta = {
    description = "Omarchy's theme engine";
    homepage = "https://github.com/basecamp/omarchy";
    license = lib.licenses.mit;
    mainProgram = "omarchy-theme-core";
    platforms = lib.platforms.linux;
  };
}
