{
  pkgs,
  omarchy,
  omarchySrc,
}:
let
  inputs = [
    pkgs.jq
    pkgs.bash
    pkgs.coreutils
    pkgs.diffutils
    pkgs.findutils
    pkgs.util-linux
  ];
  # What only Home Manager makes: a folder linked through the store to the user's
  # own files, and a folder in the store that holds a link (#2398).
  hmLinks = pkgs.runCommand "nixarchy-superwhisper-hm-links" { } ''
    mkdir -p $out/wireplumber.conf.d
    ln -s /build/superwhisper-dotfiles $out/superwhisper
    ln -s /build/superwhisper-wireplumber $out/wireplumber
    ln -s /opt/superwhisper/x.conf $out/wireplumber.conf.d/superwhisper-keep-inputs-ready.conf
  '';
  common = {
    nativeBuildInputs = inputs;
    HM_LINKS = hmLinks;
    FIXTURE_A = ./fixtures/shell-json/v4.0.6.json;
    FIXTURE_C = "${omarchySrc}/config/omarchy/shell.json";
    PRE45_HERDR_CONFIG = ./fixtures/pre45/herdr-config.toml;
    MIGRATE_SCRIPT = "${omarchy}/bin/omarchy-migrate-user";
    ORACLE_SOURCE = omarchySrc;
    NIXARCHY_USER_MIGRATIONS = omarchy.passthru.userMigrations;
    MIGRATION_LEDGER = pkgs.writeText "user-migrations-ledger.json" (
      builtins.toJSON (import ../data/user-migrations.nix)
    );
    NVIM_CONFIG = "${pkgs.omarchy-nvim-config}/share/omarchy-nvim";
    NVIM_OLD_TRANSPARENCY = ./fixtures/1672/transparency.lua;
    # The oracle's migrations call omarchy-shell-config, which reads it under set -u.
    OMARCHY_PATH = "${omarchy}/share/omarchy";
  };
  # The sandbox has no /usr/bin/env: an unpatched stub fails to exec, ping never
  # answers, and the port exits 0 having migrated nothing.
  stubs = pkgs.runCommand "nixarchy-user-migrations-stubs" { } ''
    cp -r ${./user-migrations} $out
    chmod -R u+w $out
    patchShebangs $out
  '';
  path = "${stubs}:${omarchy}/bin:${pkgs.lib.makeBinPath inputs}";
  expectedA = pkgs.runCommand "nixarchy-user-migrations-expected-a" common ''
    export PATH=${path}:$PATH
    bash ${./user-migrations/run} expected
  '';
in
pkgs.runCommand "nixarchy-user-migrations"
  (
    common
    // {
      EXPECTED_A = expectedA;
      passthru.expectedA = expectedA;
    }
  )
  ''
    export PATH=${path}:$PATH
    bash ${./user-migrations/run} check
  ''
