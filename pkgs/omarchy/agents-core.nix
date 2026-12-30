# Quattro's agent usage and account tool, `omarchy-agents-core` (#2281).
# The scripts omarchy-agent-usage-* and omarchy-agent-account-* are wrappers around it.
{
  lib,
  buildGoModule,
  coreutils,
  procps,
  runtimeShell,
  sqlite,
  writeShellScript,
  zstd,
  src,
  version,
}:
buildGoModule {
  pname = "omarchy-agents-core";
  inherit version src;
  modRoot = "cmd/omarchy-agents";
  vendorHash = null;
  env.CGO_ENABLED = 0;
  ldflags = [
    "-s"
    "-w"
  ];

  # What 1625-no-mise-edge-usage-codex.patch does to the script of older pins.
  patches = [ ./agents-core-codex.patch ];

  postPatch = ''
    substituteInPlace cmd/omarchy-agents/usage/sqlite.go \
      --replace-fail '"/usr/bin/sqlite3"' '"${lib.getExe sqlite}"'
    substituteInPlace cmd/omarchy-agents/usage/codex_store.go \
      --replace-fail '"/usr/bin/zstd"' '"${lib.getExe zstd}"'
    # A stand-in for xdg-open. Not coreutils' true: that one refuses to run under another name.
    substituteInPlace cmd/omarchy-agents/usage/agent_agy.go \
      --replace-fail '"/usr/bin/true"' '"${writeShellScript "no-browser" "exit 0"}"' \
      --replace-fail 'curPath = "/usr/bin:/bin"' 'curPath = "/run/current-system/sw/bin"'
    find cmd/omarchy-agents -name '*_test.go' -exec sed -i \
      -e 's|#!/bin/bash|#!${runtimeShell}|g' \
      -e 's|:/usr/bin:/bin"|:${coreutils}/bin"|g' \
      -e 's|"/usr/bin/sqlite3|"${lib.getExe sqlite}|g' \
      -e 's|"/usr/bin/zstd|"${lib.getExe zstd}|g' {} +
    # Nix's sleep is the multi-call coreutils, which refuses to run under another name.
    substituteInPlace cmd/omarchy-agents/accounts/accounts_test.go \
      --replace-fail 'exec.LookPath("sleep")' 'exec.LookPath("bash")' \
      --replace-fail 'exec.Command(relBin, "30")' 'exec.Command(relBin, "-c", "sleep 30; :")'
  '';
  nativeCheckInputs = [
    procps
    sqlite
    zstd
  ];

  postInstall = ''
    mv $out/bin/omarchy-agents $out/bin/omarchy-agents-core
  '';

  meta = {
    description = "Omarchy's agent usage and account tool";
    homepage = "https://github.com/basecamp/omarchy";
    license = lib.licenses.mit;
    mainProgram = "omarchy-agents-core";
    platforms = lib.platforms.linux;
  };
}
