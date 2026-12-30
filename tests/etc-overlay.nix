{ inputs, pkgs }:
# Upstream's /etc overlay, held to data/etc-overlay.nix in both directions.
#
# The tree is carried into $out/share/omarchy/etc and, apart from the rows the
# manifest classes `installed` (which modules/nixos.nix reads and declares
# through environment.etc), nothing installs it. The manifest says which files
# are ignored because something else answers them and which are ignored because
# nobody has decided yet; this makes upstream's next change force that decision
# rather than arrive silently:
#
#   a file shipped with no row       unclassified -- decide, then add a row
#   a row for a file no longer there stale -- the file went, the row must too
#
# Compared against the SHIPPED tree rather than inputs.omarchy, so the same
# diff also proves the `cp -r .` in pkgs/omarchy/default.nix still carries
# etc/ at all. It cannot be satisfied by editing the manifest alone, which is
# the whole point -- data/bin-ledger.nix makes the same argument about
# classification, and this one is about the inventory.
#
# The floor is the other half. `find` over a path that moved, or a tree that
# stopped being copied, enumerates nothing -- and every assertion over an empty
# list passes. A count below the floor is therefore a failure and not a clean
# run; `find -L` for the same reason, since $shipped may be a result symlink.
let
  inherit (pkgs) lib;

  allRows = import ../data/etc-overlay.nix;
  # An optional `edge` marker ("only" or "absent"): validated on every row, then
  # rows inactive under this pin leave the comparison (#1752). Not a version
  # string: edge's carries the run's date, so one would go stale the next day (#1940).
  isEdge = import ../pkgs/omarchy/is-quattro.nix lib (pkgs.nixarchy-omarchy or pkgs.omarchy).version;
  upstreamGreetd = builtins.pathExists "${inputs.omarchy}/default/splash/ui/greeter.qml";
  # Quattro's native session dropped uwsm's keep-shell drop-in (#2258).
  upstreamNativeSession = builtins.pathExists "${inputs.omarchy}/bin/omarchy-system-session";
  manifest = lib.filterAttrs (
    _: r:
    !(r.edge or "" == "only" && !isEdge || r.edge or "" == "absent" && isEdge)
    # A row for a file a newer pin brought, told by another file of the same update.
    && !(r ? upstreamFile && !builtins.pathExists "${inputs.omarchy}/${r.upstreamFile}")
    && !(r.removedByGreetd or false && upstreamGreetd)
    && !(r.removedByNativeSession or false && upstreamNativeSession)
  ) allRows;

  classes = [
    "covered"
    "divergent"
    "installed"
    "na"
    "native"
    "seed"
  ];

  # Checked at evaluation rather than in the script: a row with a class the
  # manifest's own header does not define, or a one-line "not applicable"
  # reason, is the rubber stamp this file exists to prevent.
  malformed = lib.attrNames (
    lib.filterAttrs (
      _: row:
      !(builtins.elem row.class classes)
      || builtins.stringLength row.reason < 80
      ||
        row ? edge
        && !(builtins.elem row.edge [
          "only"
          "absent"
        ])
    ) allRows
  );
in
if malformed != [ ] then
  throw ''
    data/etc-overlay.nix: rows with an unknown class, a reason under 80
    characters (too short to be checkable after a release), or an edge
    marker other than "only" or "absent":

      ${lib.concatStringsSep "\n      " malformed}

    Classes: ${lib.concatStringsSep ", " classes}
  ''
else
  pkgs.runCommand "nixarchy-etc-overlay"
    {
      shipped = pkgs.nixarchy-omarchy or pkgs.omarchy;
      claimed = lib.concatStringsSep "\n" (lib.attrNames manifest);
      # An edge-only row an older quattro pin lacks is reported, not failed,
      # so edge's fallback build of that pin passes (#1896).
      edgeOnly = lib.concatStringsSep "\n" (
        lib.attrNames (lib.filterAttrs (_: r: isEdge && r.edge or "" == "only") manifest)
      );
      passAsFile = [
        "claimed"
        "edgeOnly"
      ];

      # Upstream ships 40. A floor rather than the exact count, so adding a
      # classified file is a manifest edit and not two.
      floor = 30;
    }
    ''
      set -o pipefail

      # Named once, so the floor's message reports the directory that was
      # actually walked rather than the one it was meant to be.
      overlay="$shipped/share/omarchy/etc"

      find -L "$overlay" -type f -printf '%P\n' | sort >shipped.list
      sort <"$claimedPath" >claimed.list
      sort <"$edgeOnlyPath" | comm -23 - shipped.list >pending.list
      if [ -s pending.list ]; then
        echo "edge-only rows this pin does not have yet: $(tr '\n' ' ' <pending.list)"
        comm -23 claimed.list pending.list >claimed.kept && mv claimed.kept claimed.list
      fi

      found=$(wc -l <shipped.list)
      if [ "$found" -lt "$floor" ]; then
        echo "etc-overlay: found only $found files under" >&2
        echo "  $overlay" >&2
        echo "which is below the floor of $floor. Either upstream's overlay has" >&2
        echo "shrunk that far -- reclassify it -- or the tree is no longer being" >&2
        echo "copied and this check was about to pass by enumerating nothing." >&2
        exit 1
      fi

      if ! diff -u claimed.list shipped.list; then
        echo >&2
        echo "etc-overlay: data/etc-overlay.nix does not match the shipped tree." >&2
        echo "In that diff, reading against the manifest:" >&2
        echo >&2
        echo "  +path  upstream ships it and no row classifies it. Read the file," >&2
        echo "         decide what answers it here, and add a row with a reason." >&2
        echo "  -path  the row claims a file upstream no longer ships. Delete it;" >&2
        echo "         a stale row is a claim about nothing." >&2
        exit 1
      fi

      # The values modules/nixos.nix takes from upstream, so that a change there is
      # noticed (#2462). Only session.slice differs: 12.5% there, 1G here.
      memory() {
        got=$(grep -hE '^(Memory|CPU)[A-Za-z]*=' "$overlay/systemd/$1" | sort | tr '\n' ' ')
        if [ "$got" != "$2 " ]; then
          echo "etc-overlay: $1 now says '$got', not '$2'." >&2
          echo "Look at the memory settings in modules/nixos.nix, then change this line." >&2
          exit 1
        fi
      }
      memory user/session.slice.d/10-omarchy.conf "CPUWeight=500 MemoryMin=1G MemorySwapMax=0"
      memory system/user.slice.d/10-omarchy-memory.conf "MemoryMin=1G"
      memory system/user-.slice.d/10-omarchy-memory.conf "MemoryMin=1G"
      memory system/user@.service.d/20-omarchy-memory.conf "MemoryMin=1G"

      echo "etc-overlay: all $found files classified, none stale"
      touch "$out"
    ''
