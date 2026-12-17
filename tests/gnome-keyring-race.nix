# The keyring daemon the reference system ships survives a client it has
# already dropped reading a property (#2319).
# Why: docs/internals/modules/nixos.md#the-one-global-overlay-gnome-keyring-2319
{ pkgs, daemon }:
let
  python = pkgs.python3.withPackages (p: [ p.pygobject3 ]);
in
pkgs.runCommand "nixarchy-gnome-keyring-race"
  {
    nativeBuildInputs = [
      pkgs.dbus
      pkgs.gobject-introspection
      python
    ];
  }
  ''
    export HOME=$TMPDIR/home XDG_DATA_HOME=$TMPDIR/data XDG_CONFIG_HOME=$TMPDIR/cfg XDG_RUNTIME_DIR=$TMPDIR/run
    mkdir -p "$HOME" "$XDG_RUNTIME_DIR"
    chmod 700 "$XDG_RUNTIME_DIR"
    dbus-run-session --config-file=${pkgs.dbus}/share/dbus-1/session.conf -- bash -euc '
      echo -n pw | ${daemon} --unlock --components=secrets >/dev/null
      ${daemon} --start --components=secrets >/dev/null
      python3 ${./gnome-keyring-race.py} 1000
    '
    touch "$out"
  ''
