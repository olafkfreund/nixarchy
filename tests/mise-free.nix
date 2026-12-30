{ inputs, pkgs }:
let
  cfg = inputs.self.nixosConfigurations.reference.config.programs.nixarchy;
  installedMise = pkgs.lib.filterAttrs (
    name: row: pkgs.lib.hasPrefix "mise/" name && row.class == "installed"
  ) (import ../data/etc-overlay.nix);
  inherit (pkgs) lib;
  allRows = import ../data/mise-allow.nix;
  # An optional `edge` marker ("only" or "absent"), validated on every row first (#1752).
  isQuattro = import ../pkgs/omarchy/is-quattro.nix lib;
  isEdge = isQuattro pkgs.omarchy.version;
  inherit (pkgs.omarchy) src;
  hasMiseGroupDescription = lib.hasInfix ''GROUP_DESCRIPTIONS[mise]="Mise tool wrappers"'' (
    builtins.readFile "${src}/bin/omarchy"
  );
  hasAccountDispatch = lib.hasInfix "_omarchy_transform_mise_init()" (
    builtins.readFile "${src}/default/bash/init"
  );
  hasShimOrder = lib.hasInfix "omarchy_shims_dir=" (
    builtins.readFile "${src}/default/bash/env-bootstrap"
  );
  hasStateDispatch =
    builtins.pathExists "${src}/bin/omarchy-agent-account-dispatch"
    && lib.hasInfix "local/state/omarchy/agent-accounts" (
      builtins.readFile "${src}/bin/omarchy-agent-account-dispatch"
    );
  hasAgentsCore = builtins.pathExists "${src}/cmd/omarchy-agents/go.mod";
  # Quattro puts ~/.local/bin ahead of the system directories for SSH commands.
  hasLocalBinFirst = lib.hasInfix "mise/shims:@{HOME}/.local/bin:/usr" (
    builtins.readFile "${src}/install/config/ssh-command-path.sh"
  );
  badMarker = lib.attrNames (
    lib.filterAttrs (
      _: r:
      r ? edge
      && !(lib.elem r.edge [
        "only"
        "absent"
      ])
      || r ? accountDispatch && r.accountDispatch != "absent"
      || r ? agentsCore && r.agentsCore != "absent"
    ) allRows
  );
  # `edgeLines` replaces `lines` under an edge pin, where quattro words a file differently.
  active =
    lib.mapAttrs
      (
        _: r:
        removeAttrs
          (
            r
            // lib.optionalAttrs (isEdge && r ? edgeLines) { lines = r.edgeLines; }
            // lib.optionalAttrs (hasAccountDispatch && r ? accountDispatchLines) {
              lines = r.accountDispatchLines;
            }
            // lib.optionalAttrs (hasShimOrder && r ? shimOrderLines) { lines = r.shimOrderLines; }
            // lib.optionalAttrs (hasStateDispatch && r ? stateDispatchLines) {
              lines = r.stateDispatchLines;
            }
            // lib.optionalAttrs (hasLocalBinFirst && r ? localBinFirstLines) {
              lines = r.localBinFirstLines;
            }
          )
          [
            "edgeLines"
            "accountDispatchLines"
            "shimOrderLines"
            "stateDispatchLines"
            "localBinFirstLines"
            "accountDispatch"
            "agentsCore"
          ]
      )
      (
        lib.filterAttrs (
          name: r:
          !(
            r.edge or "" == "only" && !isEdge
            || r.edge or "" == "absent" && isEdge
            || r.accountDispatch or "" == "absent" && hasAccountDispatch
            || r.agentsCore or "" == "absent" && hasAgentsCore
            || name == "tree/bin/omarchy" && !hasMiseGroupDescription
          )
        ) allRows
      );
  allow = pkgs.writeText "mise-allow.json" (builtins.toJSON active);
in
assert lib.assertMsg (badMarker == [ ])
  "data/mise-allow.nix: edge must be \"only\" or \"absent\": ${lib.concatStringsSep ", " badMarker}";
assert pkgs.lib.assertMsg (
  builtins.attrNames installedMise == [ ]
) "mise-free: /etc/mise is installed";
pkgs.runCommand "nixarchy-mise-free"
  {
    nativeBuildInputs = with pkgs; [
      bash
      zsh
      fish
      python3
      coreutils
      gnugrep
    ];
  }
  ''
    export OMARCHY_PATH=${cfg.tree}
    python3 ${../.github/scripts/check-mise-free.py} \
      --allow ${allow} \
      --root "tree=$OMARCHY_PATH" \
      --root "zsh-rc=${../pkgs/omarchy/zsh-rc}" \
      --root "fish-rc=${../pkgs/omarchy/fish-rc}" \
      --root "modules=${../modules}"

    export HOME="$TMPDIR/home"
    export XDG_CONFIG_HOME="$HOME/.config"
    export XDG_DATA_HOME="$HOME/.local/share"
    export XDG_CACHE_HOME="$HOME/.cache"
    export XDG_STATE_HOME="$HOME/.local/state"
    export XDG_RUNTIME_DIR="$TMPDIR/runtime"
    mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_CACHE_HOME" \
      "$XDG_STATE_HOME" "$XDG_RUNTIME_DIR" "$TMPDIR/stub"
    chmod 700 "$XDG_RUNTIME_DIR"
    export TERM=dumb
    export MISE_LOG="$TMPDIR/mise.log"
    printf '%s\n' '#!/bin/sh' 'printf "%s\n" "$*" >> "$MISE_LOG"' > "$TMPDIR/stub/mise"
    chmod +x "$TMPDIR/stub/mise"
    export PATH="$TMPDIR/stub:$PATH"
    mise probe
    test -s "$MISE_LOG"
    : > "$MISE_LOG"

    bash --norc --noprofile -ic \
      'source "$OMARCHY_PATH/default/bash/rc"; source "$OMARCHY_PATH/default/bash/rc"; printf "\n__PATH__%s\n" "$PATH"' \
      > bash.out 2> bash.err
    zsh -f -ic \
      'source "$OMARCHY_PATH/default/zsh/rc"; source "$OMARCHY_PATH/default/zsh/rc"; printf "\n__PATH__%s\n" "$PATH"' \
      > zsh.out 2> zsh.err
    fish --no-config -ic \
      'source "$OMARCHY_PATH/default/fish/rc"; source "$OMARCHY_PATH/default/fish/rc"; printf "\n__PATH__%s\n" (string join : $PATH)' \
      > fish.out 2> fish.err

    test ! -s "$MISE_LOG" || {
      echo 'mise-free: shell rc invoked mise' >&2
      cat "$MISE_LOG" >&2
      exit 1
    }
    for shell in bash zsh fish; do
      path=$(grep '^__PATH__' "$shell.out" | tail -n 1 | cut -c 9-)
      test -n "$path" || { echo "mise-free: $shell did not print PATH" >&2; exit 1; }
      count=$(printf '%s\n' "$path" | tr : '\n' | grep -Fxc "$OMARCHY_PATH/agent-dispatch" || true)
      test "$count" -eq 1 || {
        echo "mise-free: $shell has $count agent-dispatch entries" >&2
        exit 1
      }
    done
    touch "$out"
  ''
