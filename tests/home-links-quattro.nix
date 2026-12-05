{ pkgs, ... }:
# Home Manager directory links survive quattro's user-file scripts (#1304, #1760).
let
  shipped = pkgs.nixarchy-omarchy or pkgs.omarchy;
  isEdge = import ../pkgs/omarchy/is-quattro.nix pkgs.lib shipped.version;
  migrations = shipped.passthru.userMigrations;
  # A source-only override can label these pins "dev" and bypass the edge check.
  modelPins = {
    "c3bc97e5a35245fc57e81048227e214a1ca64ee5" = "4.6.0-rc2";
    "885482ad0c17a54e8fdc4f4fe7998a21a911f14a" = "edge-20261203-885482a";
    "68a637db93ab5bdfcb839bff3005814445533ab4" = "4.6.0-rc3";
  };
  expectedVersion = modelPins.${shipped.src.rev or ""} or shipped.version;
  modelHashes = {
    "4.6.0-rc2" = "b58d1a35b2a9c6a57c27424805d15941b30e5123ff56669f276cb8ae9e654691";
    "edge-20261203-885482a" = "b58d1a35b2a9c6a57c27424805d15941b30e5123ff56669f276cb8ae9e654691";
    "4.6.0-rc3" = "187a96e9df3825636412ae9e5b1de2e44758ab801ea17b95d7145ff075d0e99e";
  };
  modelHelper = "${shipped.src}/bin/omarchy-models-launchers";
  hasModelHelper = builtins.pathExists modelHelper;
  modelSource = if hasModelHelper then builtins.readFile modelHelper else "";
  directIcons = pkgs.lib.hasInfix ''draw_icon "$vendor" "$ICONS/$icon.svg" || icon="omarchy-agent"'' modelSource;
  fallbackIcons = pkgs.lib.hasInfix ''if draw_icon "$vendor" "$FALLBACK_ICONS/$icon.svg"; then'' modelSource;
  modelShape =
    if !hasModelHelper then
      ""
    else if directIcons == fallbackIcons then
      throw "home-links-quattro: unknown or ambiguous model icon write sites"
    else if directIcons then
      "direct"
    else
      "fallback";
  modelTools = with pkgs; [
    bash
    coreutils
    diffutils
    fakeroot
    findutils
    gawk
    gnugrep
    gnused
    jq
    util-linux
  ];
  header = "<!-- Your instructions for every coding agent. Omarchy links this file into each agent harness (Claude Code, Codex, Pi, OpenCode, and the rest), so what you write here applies to all of them. -->";

  claudeDir = pkgs.writeTextDir "CLAUDE.md" "${header}\n";
  agentsDir = pkgs.writeTextDir "AGENTS.md" "${header}\n";
  emptyAgentsDir = pkgs.runCommand "nixarchy-empty-agents-dir" { } "mkdir -p $out";
  hyprDir = pkgs.writeTextDir "bindings.lua" "  o.bind(\"SUPER + CTRL + X\", \"Toggle dictation\", \"omarchy-dictation toggle\")\n";
  qtengineDir = pkgs.writeTextDir "config.json" ''{"theme":{"iconTheme":"Yaru-blue"}}'';
  configDir = pkgs.writeTextDir "mimeapps.list" "[Default Applications]\ntext/plain=kate.desktop\n";
  # #1985: launchers a migration edits, as links into the store.
  heyLauncher = pkgs.writeText "HEY.desktop" "[Desktop Entry]\nName=HEY\nExec=omarchy-webapp-handler-hey %u\n";
  agentLauncher = pkgs.writeText "omarchy-agent.desktop" "[Desktop Entry]\nName=Agent\nIcon=agent\n";
  titlebarApps = pkgs.runCommand "nixarchy-titlebar-launchers" { } ''
    mkdir -p "$out"
    cp ${agentLauncher} "$out/foot.desktop"
    cp ${agentLauncher} "$out/Activity Monitor.desktop"
  '';
  dockConfig = ''{"bar":{"position":"bottom"},"dock":{"pinned":["folio"]}}'';
  shellConfigDir = pkgs.writeTextDir "shell.json" "${dockConfig}\n";
in
assert expectedVersion == shipped.version;
pkgs.runCommand "nixarchy-home-links-quattro"
  {
    nativeBuildInputs = [
      pkgs.bash
      pkgs.coreutils
      pkgs.diffutils
      pkgs.fakeroot
      pkgs.util-linux
      pkgs.findutils
      pkgs.gawk
      pkgs.gnugrep
      pkgs.gnused
      pkgs.jq
      pkgs.xdg-utils
    ];
  }
  (
    if !isEdge && modelShape == "" then
      ''
        echo "SKIP home-links-quattro: edge pin only"
        touch "$out"
      ''
    else
      ''
        set -euo pipefail
        export LC_ALL=C

        [[ $TMPDIR == "''${NIX_BUILD_TOP:?}" && $TMPDIR == /* && $TMPDIR != / && $(realpath -e "$TMPDIR") == "$TMPDIR" ]]
        export HOME=$TMPDIR/home
        export XDG_CONFIG_HOME=$HOME/.config
        export XDG_DATA_HOME=$HOME/.local/share
        export XDG_STATE_HOME=$HOME/.local/state
        export XDG_CACHE_HOME=$HOME/.cache
        export XDG_CONFIG_DIRS=$TMPDIR/xdg-config
        export XDG_DATA_DIRS=$TMPDIR/xdg-data
        export OMARCHY_PATH=${shipped}/share/omarchy

        mkdir -p "$TMPDIR/bin" "$XDG_CONFIG_DIRS" "$XDG_DATA_DIRS/applications"
        export PATH=$TMPDIR/bin:$PATH

        printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Chromium' 'Exec=chromium %U' > "$XDG_DATA_DIRS/applications/chromium-browser.desktop"
        printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Firefox' 'Exec=firefox %u' > "$XDG_DATA_DIRS/applications/firefox.desktop"
        printf '%s\n' '[MIME Cache]' 'x-scheme-handler/http=firefox.desktop;chromium-browser.desktop;' > "$XDG_DATA_DIRS/applications/mimeinfo.cache"
        cp --no-preserve=mode "${shipped}/share/applications/omarchy-HEY.desktop" "$XDG_DATA_DIRS/applications/omarchy-HEY.desktop"

        for command in omarchy-notification-send omarchy-launch-editor omarchy-theme-set-icons chromium firefox; do
          printf '%s\n' '#!${pkgs.bash}/bin/bash' 'exit 0' > "$TMPDIR/bin/$command"
        done
        printf '%s\n' '#!${pkgs.bash}/bin/bash' 'echo backed-up' > "$TMPDIR/bin/omarchy-i18n"
        printf '%s\n' '#!${pkgs.bash}/bin/bash' 'echo dark' > "$TMPDIR/bin/omarchy-theme-color"
        chmod +x "$TMPDIR/bin/"*

        fails=()
        fail() {
          echo "FAILED $1: $2" >&2
          fails+=("$1: $2")
        }

        reset_home() {
          [[ $HOME == "$TMPDIR/home" && $(realpath -m "$HOME") == "$HOME" ]] || return 1
          rm -rf "$HOME"
          mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$XDG_CACHE_HOME"
        }

        snapshot() {
          find "$HOME" -printf '%y %m %n %u %p %l\n' | sort
          find -L "$HOME" -printf '%y %m %n %u %p %l\n' | sort
          find -L "$HOME" -type f -print0 | sort -z | xargs -0 -r sha256sum
        }

        run_unchanged() {
          local name=$1
          shift
          snapshot > "$TMPDIR/before"
          local rc=0
          "$@" > "$TMPDIR/$name.out" 2> "$TMPDIR/$name.err" || rc=$?
          snapshot > "$TMPDIR/after"
          if (( rc != 0 )); then
            fail "$name" "exited $rc"
          fi
          if ! diff -u "$TMPDIR/before" "$TMPDIR/after" > "$TMPDIR/$name.diff"; then
            cat "$TMPDIR/$name.diff" >&2
            fail "$name" "home snapshot changed"
          fi
        }

        ${pkgs.lib.optionalString (modelShape != "") ''
          (
            modelShape=${modelShape}
            modelTools=${pkgs.lib.makeBinPath modelTools}
            upstreamHelper=${modelHelper}
            upstreamHash=${pkgs.lib.escapeShellArg (modelHashes.${shipped.version} or "")}
            modelMigrationPresent=${
              if builtins.pathExists "${shipped.src}/migrations/1796124612.sh" then "1" else "0"
            }
            migrationPackage=${migrations}
            legacyTile=${./fixtures/quattro-model-icons/legacy-model-local.svg}
            storeDir=${emptyAgentsDir}
            source ${./fixtures/quattro-model-icons/check.sh}
          )
        ''}

        # 1. ~/.claude a link to a store dir holding CLAUDE.md.
        reset_home
        mkdir -p "$HOME/.agents"
        printf '%s\n' '${header}' > "$HOME/.agents/AGENTS.md"
        ln -s ${claudeDir} "$HOME/.claude"
        run_unchanged "claude-dir" bash "$OMARCHY_PATH/bin/omarchy-agent-instructions" claude

        # 2. ~/.agents a link to a store dir holding AGENTS.md (header only), plus a regular ~/.codex/AGENTS.md.
        reset_home
        ln -s ${agentsDir} "$HOME/.agents"
        mkdir -p "$HOME/.codex"
        printf 'my rules\n' > "$HOME/.codex/AGENTS.md"
        rc=0
        bash "$OMARCHY_PATH/bin/omarchy-agent-instructions" codex > "$TMPDIR/agents-dir.out" 2> "$TMPDIR/agents-dir.err" || rc=$?
        (( rc == 0 )) || fail "agents-dir" "exited $rc"
        [[ -L $HOME/.agents && $(readlink "$HOME/.agents") == "${agentsDir}" ]] || fail "agents-dir" "~/.agents link changed"
        [[ -L $HOME/.codex/AGENTS.md && $(readlink "$HOME/.codex/AGENTS.md") == "$HOME/.agents/AGENTS.md" ]] || fail "agents-dir" "~/.codex/AGENTS.md not linked"
        [[ -f $HOME/.codex/AGENTS.md.bak && $(<"$HOME/.codex/AGENTS.md.bak") == "my rules" ]] || fail "agents-dir" "~/.codex/AGENTS.md.bak wrong or missing"

        reset_home
        ln -s ${emptyAgentsDir} "$HOME/.agents"
        mkdir -p "$HOME/.codex"
        printf 'my rules\n' > "$HOME/.codex/AGENTS.md"
        run_unchanged "agents-dir-missing-shared" bash "$OMARCHY_PATH/bin/omarchy-agent-instructions" codex
        grep -qxF '~/.agents/AGENTS.md is managed elsewhere and does not exist; no harness was linked' "$TMPDIR/agents-dir-missing-shared.err" || fail "agents-dir-missing-shared" "missing explanation"

        # 3. XDG_CONFIG_HOME/hypr a link to a store dir holding bindings.lua with the legacy line.
        reset_home
        ln -s ${hyprDir} "$XDG_CONFIG_HOME/hypr"
        run_unchanged "hypr-dir-1794387387" bash "${migrations}/scripts/1794387387.sh"

        # 4. XDG_CONFIG_HOME/qtengine a link to a store dir holding config.json (Yaru-blue).
        reset_home
        ln -s ${qtengineDir} "$XDG_CONFIG_HOME/qtengine"
        run_unchanged "qtengine-dir-set-qt" bash "$OMARCHY_PATH/bin/omarchy-theme-set-qt"

        reset_home
        ln -s ${qtengineDir} "$XDG_CONFIG_HOME/qtengine"
        run_unchanged "qtengine-dir-1794397144" env DBUS_SESSION_BUS_ADDRESS=stub bash "${migrations}/scripts/1794397144.sh"

        # 5. XDG_CONFIG_HOME itself a link to a store dir holding mimeapps.list (text/plain line).
        reset_home
        rmdir "$XDG_CONFIG_HOME"
        ln -s ${configDir} "$XDG_CONFIG_HOME"
        run_unchanged "config-dir-editor-unless-chosen" bash "$OMARCHY_PATH/bin/omarchy-cmd-editor-mimetypes" --unless-chosen

        reset_home
        rmdir "$XDG_CONFIG_HOME"
        ln -s ${configDir} "$XDG_CONFIG_HOME"
        run_unchanged "config-dir-editor-explicit" bash "$OMARCHY_PATH/bin/omarchy-cmd-editor-mimetypes"

        # 6. Same store-linked XDG_CONFIG_HOME with no browser line: extracted browser lines of omarchy-provision-user.
        awk '/^\. .*nixarchy-store-owned\.sh$/ { copying=1 } copying { if (browser && !hey) { if (/^if ! store_owned/) hey=1; else exit } print; if (/xdg-mime default chromium-browser/) seen=1; else if (seen && !browser && /^fi$/) browser=1; else if (hey && /^fi$/) exit }' "$OMARCHY_PATH/bin/omarchy-provision-user" > "$TMPDIR/provision-block"
        grep -q 'xdg-mime default chromium-browser.desktop' "$TMPDIR/provision-block" || fail "config-dir-provision-browser" "patched block missing"
        [[ $(grep -c 'omarchy-HEY.desktop' "$TMPDIR/provision-block") == $(grep -c 'HEY.desktop' "$OMARCHY_PATH/bin/omarchy-provision-user") ]] || fail "config-dir-provision-browser" "HEY block cut"
        reset_home
        rmdir "$XDG_CONFIG_HOME"
        ln -s ${configDir} "$XDG_CONFIG_HOME"
        run_unchanged "config-dir-provision-browser" env BROWSER= XDG_CURRENT_DESKTOP= bash "$TMPDIR/provision-block"

        # 7. Launchers that are links into the store: the runner uses bash -euo pipefail, so a
        # write through one fails the migration and stops every later one (#1985).
        if [[ -f ${migrations}/scripts/1795961905.sh ]]; then
          reset_home
          mkdir -p "$XDG_DATA_HOME/applications"
          ln -s ${heyLauncher} "$XDG_DATA_HOME/applications/HEY.desktop"
          run_unchanged "launcher-link-1795961905" bash -euo pipefail ${migrations}/scripts/1795961905.sh
        fi
        if [[ -f ${migrations}/scripts/1795963011.sh ]]; then
          reset_home
          mkdir -p "$XDG_DATA_HOME/applications"
          shipped_agent=$(grep -l '^X-Omarchy-Titlebar-Icon=' "$OMARCHY_PATH"/default/applications/omarchy-agent-*.desktop | head -1)
          [[ -n $shipped_agent ]] || fail "launcher-link-1795963011" "no shipped agent launcher names a titlebar icon"
          ln -s ${agentLauncher} "$XDG_DATA_HOME/applications/''${shipped_agent##*/}"
          run_unchanged "launcher-link-1795963011" bash -euo pipefail ${migrations}/scripts/1795963011.sh
        fi
        if [[ -f ${migrations}/scripts/1796064502.sh ]]; then
          reset_home
          mkdir -p "$XDG_DATA_HOME/applications"
          cp --no-preserve=mode "$OMARCHY_PATH/default/applications/omarchy-agent-agy.desktop" "$HOME/stock.desktop"
          ln -s "$HOME/stock.desktop" "$XDG_DATA_HOME/applications/omarchy-agent-agy.desktop"
          run_unchanged "launcher-link-1796064502" env PATH="${shipped}/bin:$PATH" MISE_SHIMS_DIR="$HOME/no-mise-shims" \
            bash -euo pipefail ${migrations}/scripts/1796064502.sh
        fi

        for id in 1796121281 1796123140; do
          [[ -f $OMARCHY_PATH/migrations/$id.sh ]] || continue
          script=${migrations}/scripts/$id.sh
          [[ -f $script ]] || { fail "$id" "packaged migration missing"; continue; }
          case $id in
            1796121281) name=foot.desktop; icon=omarchy-terminal-logo ;;
            1796123140) name="Activity Monitor.desktop"; icon=btop-logo ;;
          esac
          echo "Testing packaged migration $id ($name)"
          reset_home
          apps="$HOME/.local/share/applications"
          launcher="$apps/$name"
          mkdir -p "$apps"
          printf '%s\n' '[Desktop Entry]' 'Name=Custom' 'Icon=custom' 'Exec=custom' > "$HOME/stock"
          sed "/^Icon=/a X-Omarchy-Titlebar-Icon=$icon" "$HOME/stock" > "$HOME/expected"
          cp "$HOME/stock" "$launcher"
          chmod 640 "$launcher"
          bash -euo pipefail "$script"
          cmp "$HOME/expected" "$launcher" || fail "$id" "eligible file content"
          [[ $(stat -c %a "$launcher") == 640 ]] || fail "$id" "eligible file mode"
          run_unchanged "repeat-$id" bash -euo pipefail "$script"

          cp "$HOME/stock" "$launcher"
          echo 'X-Omarchy-Titlebar-Icon=chosen' >> "$launcher"
          run_unchanged "custom-key-$id" bash -euo pipefail "$script"
          sed '/^Icon=/d' "$HOME/stock" > "$launcher"
          run_unchanged "no-icon-$id" bash -euo pipefail "$script"
          cp "$HOME/stock" "$HOME/link-target"
          ln -sf "$HOME/link-target" "$launcher"
          run_unchanged "writable-link-$id" bash -euo pipefail "$script"
          ln -sf "$HOME/missing" "$launcher"
          run_unchanged "dangling-link-$id" bash -euo pipefail "$script"
          rm "$launcher"
          rmdir "$apps"
          mkdir "$HOME/dotfiles"
          cp "$HOME/stock" "$HOME/dotfiles/$name"
          for target in "${titlebarApps}" "$HOME/dotfiles"; do
            ln -s "$target" "$apps"
            run_unchanged "linked-dir-$id" bash -euo pipefail "$script"
            rm "$apps"
          done

          mv "$XDG_DATA_HOME" "$HOME/dotfiles-share"
          ln -s "$HOME/dotfiles-share" "$XDG_DATA_HOME"
          mkdir "$apps"
          cp "$HOME/stock" "$launcher"
          run_unchanged "launcher-share-link-$id" bash -euo pipefail "$script"
          rm "$XDG_DATA_HOME"
          mv "$HOME/dotfiles-share" "$XDG_DATA_HOME"

          cp "$HOME/stock" "$launcher"
          cp "$HOME/stock" "$HOME/race-target"
          printf '%s\n' '#!${pkgs.bash}/bin/bash' 'set -eu' '${pkgs.coreutils}/bin/chmod "$@"' \
            'ln -sf "$HOME/race-target" "$LAUNCHER"' 'touch "$HOME/swapped"' > "$TMPDIR/bin/chmod"
          ${pkgs.coreutils}/bin/chmod +x "$TMPDIR/bin/chmod"
          LAUNCHER="$launcher" bash -euo pipefail "$script"
          rm "$TMPDIR/bin/chmod"
          [[ -f $HOME/swapped ]] || fail "$id" "chmod did not inject swap"
          [[ -L $launcher && $(readlink "$launcher") == "$HOME/race-target" ]] || fail "$id" "swapped link replaced"
          cmp "$HOME/stock" "$HOME/race-target" || fail "$id" "race target changed"
          [[ $(find "$apps" -mindepth 1 ! -name "$name" -print) == "" ]] || fail "$id" "temporary file left behind"
        done

        # A writable dotfiles link also stays untouched. A store-linked directory
        # makes its shell.json a regular file even though it belongs to Home Manager.
        for id in 1796068910 1796068911; do
          script=${migrations}/scripts/$id.sh
          [[ -f $script ]] || continue
          reset_home
          mkdir -p "$XDG_CONFIG_HOME/omarchy" "$XDG_STATE_HOME/omarchy/workspace-layouts"
          printf '%s\n' 'o.workspace_mode({ default = "floating" })' > "$XDG_STATE_HOME/omarchy/workspace-layouts/default.lua"
          printf '%s\n' '${dockConfig}' > "$HOME/dotfiles.json"
          ln -s "$HOME/dotfiles.json" "$XDG_CONFIG_HOME/omarchy/shell.json"
          run_unchanged "shell-config-link-$id" env PATH="${shipped}/bin:$PATH" bash -euo pipefail "$script"

          reset_home
          ln -s ${shellConfigDir} "$XDG_CONFIG_HOME/omarchy"
          run_unchanged "shell-config-store-$id" bash -euo pipefail "$script"
        done

        # Positive control: regular ~/.claude with no CLAUDE.md must produce a snapshot diff.
        reset_home
        mkdir -p "$HOME/.agents" "$HOME/.claude"
        printf '%s\n' '${header}' > "$HOME/.agents/AGENTS.md"
        snapshot > "$TMPDIR/before"
        rc=0
        bash "$OMARCHY_PATH/bin/omarchy-agent-instructions" claude > "$TMPDIR/pos.out" 2> "$TMPDIR/pos.err" || rc=$?
        snapshot > "$TMPDIR/after"
        (( rc == 0 )) || fail "snapshot-blind" "positive control exited $rc"
        if diff -u "$TMPDIR/before" "$TMPDIR/after" > "$TMPDIR/pos.diff"; then
          fail "snapshot-blind" "snapshot diff was empty"
        elif ! grep -q 'CLAUDE\.md' "$TMPDIR/pos.diff"; then
          fail "snapshot-blind" "CLAUDE.md did not appear in diff"
        fi

        if (( ''${#fails[@]} > 0 )); then
          exit 1
        fi
        touch "$out"
      ''
  )
