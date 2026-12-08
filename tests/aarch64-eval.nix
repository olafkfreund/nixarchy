{
  pkgs,
  aarch64Vm,
}:
# nixarchy still evaluates for aarch64-linux (#2152).
#
# It proves EVALUATION only: the vm configuration, built for aarch64-linux,
# yields a system derivation. CI has no ARM builder, so nothing is built or
# booted. The weekly arm64 build covers nixarchy's own packages; a package that
# evaluates and then fails to build (ttfx's golden test, #2152) is invisible here.
#
# It catches what an x86-only change breaks at evaluation, the shape of the
# blockers in #2152: an input with no packages.aarch64-linux, a preinstalled
# package whose meta.platforms omits aarch64, an x86-only option set on every
# machine. Each fails as "attribute 'aarch64-linux' missing" or "Refusing to
# evaluate package".
let
  # A value, not a store path: a drvPath with its context would make this check
  # depend on the aarch64 toplevel and try to build it (tests/AGENTS.md). The
  # store name, not the hash, as stable-eval.nix does.
  toplevel = builtins.substring 44 (-1) (
    builtins.unsafeDiscardStringContext aarch64Vm.config.system.build.toplevel.drvPath
  );
  # Not `system`: runCommand reads that as the builder's platform (x86_64 in CI).
  evalSystem = aarch64Vm.pkgs.stdenv.hostPlatform.system;
in
pkgs.runCommand "nixarchy-aarch64-eval" { inherit toplevel evalSystem; } ''
  echo "the $evalSystem system evaluates: $toplevel"

  # An empty or unexpected value would pass everything below while proving
  # nothing, so refuse it.
  case "$toplevel" in
    */*) ;;
    nixos-system-?*.drv) toplevel_ok=1 ;;
  esac
  [ "''${toplevel_ok:-}" = 1 ] || {
    echo "::error::the aarch64 toplevel is not a system derivation name: '$toplevel'" >&2
    exit 1
  }
  [ "$evalSystem" = aarch64-linux ] || {
    echo "::error::the configuration evaluated for $evalSystem, not aarch64-linux" >&2
    exit 1
  }

  echo "PROVEN: nixarchy evaluates for aarch64-linux."
  echo "NOT PROVEN: that it builds or boots there."
  touch $out
''
