{ inputs, pkgs }:
# #2358, #2360: children of the shell inherited the QT_PLUGIN_PATH and QML path
# that quickshell's compiled Qt wrapper prefixes, so a Qt AppImage with its own
# Qt loaded the system's xcb plugin and aborted. flake.nix saves the session's
# values before that wrapper runs, and patches quickshell to restore them in the
# environment every child starts from.
#
# This runs the real public executables, quickshell and qs (whose wrapper
# re-enters quickshell), headless over a copy of the built shell, and reads the
# environment of four children: a Process item, a raw Quickshell.execDetached,
# Util.execArgv and Util.execDetached. The control is the shell's own live
# environment, which must keep the wrapper's paths.
let
  system = pkgs.stdenv.hostPlatform.system;
  omarchy = inputs.self.packages.${system}.omarchy;
  quickshell = pkgs.lib.findFirst (
    d: (d.pname or "") == "quickshell"
  ) null omarchy.passthru.runtimeDeps;
in
assert pkgs.lib.assertMsg (
  quickshell != null
) "shell-child-env: no quickshell in omarchy.passthru.runtimeDeps; nothing to check";
pkgs.runCommand "nixarchy-shell-child-env"
  {
    nativeBuildInputs = [ pkgs.qt6.qtbase ];
  }
  ''
    set -euo pipefail
    cp -r ${omarchy}/share/omarchy/shell shell
    chmod -R u+w shell
    cat > shell/probe-2358.qml <<'EOF'
    import Quickshell
    import Quickshell.Io
    import QtQuick
    import qs.Commons
    ShellRoot {
      property string d: Quickshell.env("PROBE_DIR")
      Process {
        running: true
        command: ["sh", "-c", 'env -0 > "$1"', "sh", d + "/proc"]
      }
      Component.onCompleted: {
        Util.execArgv(["sh", "-c", 'env -0 > "$1"', "sh", d + "/argv"])
        Util.execDetached("env -0 > " + Util.shellQuote(d + "/detached"))
        Quickshell.execDetached(["sh", "-c", 'env -0 > "$1"', "sh", d + "/raw"])
        Quickshell.execDetached(["sh", "-c", 'printf "%s\\0%s\\0" "$1" "$2" > "$3"', "sh",
          "QT_PLUGIN_PATH=" + Quickshell.env("QT_PLUGIN_PATH"),
          "NIXPKGS_QT6_QML_IMPORT_PATH=" + Quickshell.env("NIXPKGS_QT6_QML_IMPORT_PATH"),
          d + "/self"])
      }
      Timer { interval: 3000; running: true; onTriggered: Qt.quit() }
    }
    EOF

    # The value of $2 in env -0 dump $1, or <unset>.
    val() {
      while IFS= read -r -d "" l; do
        case $l in "$2="*) printf '%s\n' "''${l#*=}"; return ;; esac
      done < "$1"
      echo "<unset>"
    }
    fail=0
    expect() { # file var want
      got=$(val "$1" "$2")
      if [ "$got" != "$3" ]; then echo "FAIL: $1: $2=$got, want $3"; fail=1; fi
    }
    children="proc raw argv detached"

    run() { # exe case env...
      exe=$1 name=$2; shift 2
      d=$PWD/out-$exe-$name; mkdir -p "$d/home" "$d/rt"; chmod 700 "$d/rt"
      env -i HOME="$d/home" XDG_RUNTIME_DIR="$d/rt" QT_QPA_PLATFORM=offscreen \
        PATH=${
          pkgs.lib.makeBinPath [
            pkgs.bash
            pkgs.coreutils
            pkgs.gnugrep
          ]
        } \
        PROBE_DIR="$d" "$@" \
        timeout 30 ${quickshell}/bin/$exe -p "$PWD/shell/probe-2358.qml" > "$d/log" 2>&1 || true
      for f in $children self; do
        for _ in $(seq 50); do [ -s "$d/$f" ] && break; sleep 0.2; done
        [ -s "$d/$f" ] || { echo "REFUSED: $exe/$name: no $f child ran"; cat "$d/log"; exit 1; }
      done
      # O2: the shell itself keeps the wrapper's paths.
      own=$(val "$d/self" QT_PLUGIN_PATH)
      case "$own" in *qtbase-*/lib/qt-6/plugins*) ;; *) echo "FAIL: $exe/$name: the shell's own plugin path lacks qtbase: $own"; fail=1 ;; esac
      case "$own" in *qtimageformats-*/lib/qt-6/plugins*) ;; *) echo "FAIL: $exe/$name: the shell's own plugin path lacks qtimageformats: $own"; fail=1 ;; esac
      ownqml=$(val "$d/self" NIXPKGS_QT6_QML_IMPORT_PATH)
      case "$ownqml" in /nix/store/*) ;; *) echo "FAIL: $exe/$name: the shell's own QML path lacks the wrapper's: $ownqml"; fail=1 ;; esac
      for f in $children; do
        if grep -zq '^NIXARCHY_CHILD_' "$d/$f"; then echo "FAIL: $exe/$name/$f keeps NIXARCHY_CHILD_*"; fail=1; fi
      done
      echo "$exe/$name: the shell's own QT_PLUGIN_PATH has $(echo "$own" | tr : '\n' | wc -l) entries"
    }

    for exe in quickshell qs; do
      run $exe set QT_PLUGIN_PATH=/session/fcitx NIXPKGS_QT6_QML_IMPORT_PATH=/session/qml
      for f in $children; do
        expect out-$exe-set/$f QT_PLUGIN_PATH /session/fcitx
        expect out-$exe-set/$f NIXPKGS_QT6_QML_IMPORT_PATH /session/qml
      done
      run $exe unset
      for f in $children; do
        expect out-$exe-unset/$f QT_PLUGIN_PATH "<unset>"
        expect out-$exe-unset/$f NIXPKGS_QT6_QML_IMPORT_PATH "<unset>"
      done
      run $exe empty QT_PLUGIN_PATH= NIXPKGS_QT6_QML_IMPORT_PATH=
      for f in $children; do
        expect out-$exe-empty/$f QT_PLUGIN_PATH ""
        expect out-$exe-empty/$f NIXPKGS_QT6_QML_IMPORT_PATH ""
      done
    done
    [ $fail = 0 ] || { echo "Children of the shell inherit quickshell's wrapper Qt paths (#2358, #2360)."; exit 1; }
    touch $out
  ''
