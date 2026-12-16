# Quattro's agent desktop tool (omarchy-agent-computer, omarchy-agent-browser) runs on
# NixOS: no Arch path left, a store interpreter in every launcher, its libraries load, and
# every program it runs is a runtime dependency (#2295, #2297). A pin without the tool
# (main's v4.6.x tag) has nothing to check, and says so.
{ pkgs, ... }:
let
  inherit (pkgs) lib;
  omarchy = pkgs.nixarchy-omarchy or pkgs.omarchy;
  tree = "${omarchy}/share/omarchy";
  ships = builtins.pathExists "${omarchy.src}/bin/omarchy-agent-computer";
  # What omarchy_computer runs by name (subprocess, desktop.lua and the nested session).
  programs = "grim hyprctl Hyprland dbus-run-session dbus-update-activation-environment busctl env sh seq";
in
pkgs.runCommand "nixarchy-agent-computer" { } (
  if !ships then
    ''
      echo "agent-computer: this Omarchy pin has no omarchy-agent-computer; nothing to check"
      touch $out
    ''
  else
    ''
      set -euo pipefail
      pkg=${tree}/default/computer
      bins="${tree}/bin/omarchy-agent-computer ${tree}/bin/omarchy-agent-browser"

      if hits=$(grep -rnE '/usr/(lib|bin|share)' $pkg/omarchy_computer $bins); then
        echo "agent-computer: an Arch path is left:" >&2
        echo "$hits" >&2
        exit 1
      fi

      py=$(sed -n 's|.* exec \(/nix/store/[^ ]*\) -m omarchy_computer .*|\1|p' ${tree}/bin/omarchy-agent-computer)
      if [ -z "$py" ] || [ ! -x "$py" ]; then
        echo "agent-computer: omarchy-agent-computer does not exec a store interpreter" >&2
        exit 1
      fi
      for f in ${tree}/bin/omarchy-agent-browser $pkg/omarchy_computer/desktop.lua; do
        if ! grep -qF "$py -m omarchy_computer." "$f"; then
          echo "agent-computer: $f does not run $py" >&2
          exit 1
        fi
      done

      HOME=$TMPDIR PYTHONPATH=$pkg "$py" ${./agent-computer.py}

      missing=""
      for p in ${programs}; do
        found=""
        for d in ${
          lib.concatMapStringsSep " " (d: "${lib.getBin d}/bin") omarchy.passthru.runtimeDeps
        }; do
          if [ -x "$d/$p" ]; then
            found=1
            break
          fi
        done
        [ -n "$found" ] || missing="$missing $p"
      done
      if [ -n "$missing" ]; then
        echo "agent-computer: not in omarchy.passthru.runtimeDeps:$missing" >&2
        exit 1
      fi
      touch $out
    ''
)
