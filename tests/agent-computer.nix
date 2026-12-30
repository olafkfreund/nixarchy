# Quattro's agent desktop tool (omarchy-agent-computer, omarchy-agent-browser) runs on
# NixOS: no Arch path left, a store interpreter in every launcher, its libraries load, and
# every program it runs is a runtime dependency (#2295, #2297). A pin without the tool
# (main's v4.6.x tag) has nothing to check, and says so.
{ pkgs, ... }:
let
  inherit (pkgs) lib;
  omarchy = pkgs.nixarchy-omarchy or pkgs.omarchy;
  tree = "${omarchy}/share/omarchy";
  # Quattro 3592a45 made both tools, and email, one Go program (#2281).
  isGo = builtins.pathExists "${omarchy.src}/cmd/omarchy-computer/go.mod";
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
    ''
    + lib.optionalString isGo ''
      program=$(readlink -f ${tree}/bin/omarchy-computer-core)
      agents=$(readlink -f ${tree}/bin/omarchy-agents-core)
      for path in /usr/lib/at-spi-bus-launcher /usr/lib/at-spi2-registryd /usr/share/zoneinfo/zone.tab \
        /usr/bin/sqlite3 /usr/bin/zstd /usr/bin/true /usr/bin:/bin; do
        for exe in "$program" "$agents"; do
          if grep -qaF "$path" "$exe"; then
            echo "agent-computer: ''${exe##*/} still names $path" >&2
            exit 1
          fi
        done
      done
      # Where it looks for apps when XDG_DATA_DIRS is unset; Go's own MIME table names /usr too.
      if ! grep -qaF /run/current-system/sw/share "$program"; then
        echo "agent-computer: no app folder for an unset XDG_DATA_DIRS" >&2
        exit 1
      fi
      if ! grep -qaF HYPRLAND_NO_SD_VARS=1 "$program"; then
        echo "agent-computer: the agent's desktop would replace the person's display in the user manager" >&2
        exit 1
      fi
      # A failed helper launch is ignored, so each path the programs name must exist.
      for want in libexec/at-spi-bus-launcher libexec/at-spi2-registryd share/zoneinfo/zone.tab; do
        found=$(grep -aoE "/nix/store/[a-z0-9]{32}-[A-Za-z0-9.+_-]+/$want" "$program" | sort -u)
        [ -n "$found" ] && [ -e "$found" ] || { echo "agent-computer: no $want: $found" >&2; exit 1; }
      done
      for want in bin/sqlite3 bin/zstd; do
        found=$(grep -aoE "/nix/store/[a-z0-9]{32}-[A-Za-z0-9.+_-]+/$want" "$agents" | sort -u)
        [ -n "$found" ] && [ -x "$found" ] || { echo "agent-computer: no $want: $found" >&2; exit 1; }
      done
    ''
    + lib.optionalString (!isGo) ''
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

      # desktop.py ignores a failed helper launch, so a wrong path would leave the
      # nested desktop up with no accessibility: each must exist.
      helpers=$(grep -oE '/nix/store/[^"]*/libexec/at-spi[a-z0-9-]*' $pkg/omarchy_computer/desktop.py | sort -u)
      if [ "$(echo "$helpers" | grep -c .)" != 2 ]; then
        echo "agent-computer: desktop.py names $(echo "$helpers" | grep -c .) AT-SPI helpers, not 2: $helpers" >&2
        exit 1
      fi
      for exe in $helpers; do
        [ -x "$exe" ] || { echo "agent-computer: $exe is not an executable" >&2; exit 1; }
      done

      HOME=$TMPDIR PYTHONPATH=$pkg "$py" ${./agent-computer.py}
    ''
    + ''

      # Each launcher starts its own module: its argparse help names an option only that tool has.
      help_names() {
        local tool=$1 word=$2 help
        shift 2
        help=$(HOME=$TMPDIR OMARCHY_PATH=${tree} ${tree}/bin/omarchy-agent-$tool "$@" 2>&1) || {
          echo "agent-computer: omarchy-agent-$tool $* failed: $help" >&2
          exit 1
        }
        case $help in
          *"$word"*) ;;
          *) echo "agent-computer: omarchy-agent-$tool $* does not name $word: $help" >&2; exit 1 ;;
        esac
      }
      export PATH=${tree}/bin:$PATH # the wrappers find their program there, as in a session
      help_names computer --foreground windows --help
      help_names browser --new-tab open --help
      ${lib.optionalString isGo "help_names email --timeout wait --help"}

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
