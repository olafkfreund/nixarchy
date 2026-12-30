# Quattro's agent desktop, browser and email tool, `omarchy-computer-core` (#2281).
# The scripts omarchy-agent-computer, -browser and -email are wrappers around it.
{
  lib,
  buildGoModule,
  at-spi2-core,
  bash,
  coreutils,
  libxkbcommon,
  runtimeShell,
  tzdata,
  src,
  version,
}:
buildGoModule {
  pname = "omarchy-computer-core";
  inherit version src;
  modRoot = "cmd/omarchy-computer";
  vendorHash = "sha256-uGWEtCs06PKNvj5CcFfzz1atCU3kyXyv7KFXy2CfqTQ=";
  env.CGO_ENABLED = 0;
  ldflags = [
    "-s"
    "-w"
  ];

  # A Hyprland that opens the login seat tells the user manager its display, and the agent's nested
  # one then replaces the person's there: their shell is no longer found (#2281). No libseat backend
  # is called `none`, so it runs without a seat. HYPRLAND_NO_SD_VARS stops only one of its two writes.
  postPatch = ''
    substituteInPlace cmd/omarchy-computer/desktop.go \
      --replace-fail '"env", "-u", "NOTIFY_SOCKET", "OMARCHY_AGENT_HOST="' '"env", "-u", "NOTIFY_SOCKET", "LIBSEAT_BACKEND=none", "OMARCHY_AGENT_HOST="' \
      --replace-fail '"/usr/lib/at-spi-bus-launcher"' '"${at-spi2-core}/libexec/at-spi-bus-launcher"' \
      --replace-fail '"/usr/lib/at-spi2-registryd"' '"${at-spi2-core}/libexec/at-spi2-registryd"'
    substituteInPlace cmd/omarchy-computer/workspace.go \
      --replace-fail '"/usr/local/share", "/usr/share"' '"/run/current-system/sw/share"'
    # Where purchases are offered for: the country of the time zone (#2432).
    substituteInPlace cmd/omarchy-computer/shop.go \
      --replace-fail '"/usr/share/zoneinfo/zone.tab"' '"${tzdata}/share/zoneinfo/zone.tab"'
    find cmd/omarchy-computer -name '*_test.go' -exec sed -i 's|#!/bin/bash|#!${runtimeShell}|g' {} +
    substituteInPlace cmd/omarchy-computer/shop_test.go \
      --replace-fail /usr/bin/ ${coreutils}/bin/
    substituteInPlace cmd/omarchy-computer/desk_test.go \
      --replace-fail 't.Setenv("PATH", "/usr/bin")' 't.Setenv("PATH", "${coreutils}/bin:${bash}/bin")'
  '';
  # Its keymap test skips without xkbcli.
  nativeCheckInputs = [ libxkbcommon ];

  postInstall = ''
    mv $out/bin/omarchy-computer $out/bin/omarchy-computer-core
  '';

  meta = {
    description = "Omarchy's agent desktop, browser and email tool";
    homepage = "https://github.com/basecamp/omarchy";
    license = lib.licenses.mit;
    mainProgram = "omarchy-computer-core";
    platforms = lib.platforms.linux;
  };
}
