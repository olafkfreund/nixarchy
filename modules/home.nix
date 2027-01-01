inputs:
{
  # Declared with a default: home-manager only passes osConfig when it is used
  # as a NixOS module, and referencing an undefined argument would break every
  # standalone configuration.
  osConfig ? null,
  config,
  options,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.nixarchy;
  # Why: docs/internals/modules/nixos.md#built-from-your-nixpkgs-through-this-flakes-overla
  # Reuse NixOS's already-extended nixarchyPkgs when Home Manager shares its
  # global pkgs, avoiding a duplicate pkgs.extend fixpoint and omarchy re-eval
  # per user while keeping standalone and non-global-pkgs homes independent.
  nixarchyPkgs =
    if
      osConfig != null
      && (osConfig.home-manager.useGlobalPkgs or false)
      && (osConfig._module.args or { }) ? nixarchyPkgs
    then
      osConfig._module.args.nixarchyPkgs
    else
      inputs.self.lib.overlayPkgs pkgs;

  # Why: docs/internals/modules/home.md#what-omarchy-path-points-at-and-the-source-of-ever
  omarchyPath = osConfig.programs.nixarchy.tree or "${cfg.package}/share/omarchy";

  chooserPortal = osConfig.programs.nixarchy.fileManager.chooserPortal or null;
  chooserPreference =
    if chooserPortal == null then
      ""
    else if chooserPortal == "gtk" then
      "gtk"
    else
      "${chooserPortal};gtk";

  # The stock menu's MenuModel.js, with #1311's patch, for the apps that import it (#1314).
  menuModelSrc = pkgs.runCommandLocal "nixarchy-menu-model" { } ''
    install -Dm444 ${omarchyPath}/shell/plugins/menu/MenuModel.js "$out/shell/plugins/menu/MenuModel.js"
  '';

  # Why: the post-boot.d hook below seeds hyprland-mimeapps.list at login (#1342).
  seedMimeapps = pkgs.writeShellApplication {
    name = "nixarchy-seed-mimeapps";
    runtimeInputs = [ pkgs.coreutils ];
    text = builtins.readFile ../pkgs/seed-hyprland-mimeapps.sh;
  };

  # Upstream's user menu file, which nixarchy does not write -- named here
  # because the activation below has to undo an older nixarchy having done so.
  menuExtensionPath = "${config.xdg.configHome}/omarchy/extensions/omarchy-menu.jsonc";

  # The local model is configured on the SYSTEM side -- it is a service and a
  # package set -- but its provider files live in a home. Read across rather
  # than declared twice, so the address the server binds and the address the
  # agents dial cannot disagree.
  #
  # `enable = false` when there is no osConfig: a standalone home-manager user
  # has no NixOS module to have turned this on, so every option below it is
  # inert and nothing is written.
  localAi = {
    enable = false;
    agents = [ ];
    model = "";
    contextWindow = 0;
    resolved.endpoint = "";
  }
  // (osConfig.programs.nixarchy.localAi or { });

  # The coding agent the menu treats as default, when the configuration names
  # one. Null on a standalone home-manager user, exactly like localAi above:
  # there is no NixOS module to have set it.
  defaultAgent = osConfig.programs.nixarchy.defaultAgent or null;
  # Omarchy 4.5's launcher only accepts agy. Keep the old option spelling for
  # existing hosts while writing the id the launcher can actually run.
  selectedDefaultAgent = if defaultAgent == "gemini" then "agy" else defaultAgent;

  # #623 and #630, read across from the NixOS side for the same reason
  # `localAi` above is: these are machine decisions -- a package installed, a
  # language server on PATH -- whose effect is a file in somebody's home. A
  # second option here would be a second answer to the same question.
  #
  # `or` defaults throughout, because a standalone home-manager user has no
  # NixOS module to have set any of them and every block below must then be
  # inert.
  mcpEnabled = osConfig.programs.nixarchy.mcp or false;
  vmMcp = mcpEnabled && (osConfig.programs.nixarchy.enable or false);
  vmClients = [
    "claude"
    "codex"
    "opencode"
  ]
  ++ lib.optional piMcp "pi";
  vmRegistration = lib.getExe (pkgs.callPackage ../pkgs/microvm-mcp-remove.nix { });
  vmWriter =
    client:
    let
      what = "the nixarchy VM MCP server";
      file =
        {
          claude = "${config.home.homeDirectory}/.claude.json";
          codex = "${config.home.homeDirectory}/.codex/config.toml";
          opencode = "${config.xdg.configHome}/opencode/opencode.json";
          pi = "$HOME/.pi/agent/mcp.json";
        }
        .${client};
      command = "${config.home.profileDirectory}/bin/nixarchy-vm-mcp-${client}";
      section =
        if client == "opencode" then
          "mcp"
        else if client == "codex" then
          "mcp_servers"
        else
          "mcpServers";
      entry =
        if client == "opencode" then
          {
            type = "local";
            command = [ command ];
          }
        else
          { inherit command; };
      json = pkgs.writeText "vm-mcp-${client}.json" (builtins.toJSON { ${section}.nixarchy-vm = entry; });
      toml = pkgs.writeText "vm-mcp-codex.toml" ''
        [mcp_servers.nixarchy-vm]
        command = ${builtins.toJSON command}
      '';
    in
    if !(vmMcp && builtins.elem client vmClients) then
      lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        run ${vmRegistration} remove "${file}" ${section} ${if client == "codex" then toml else json}
      ''
    else if client == "codex" then
      appendToml {
        inherit what file toml;
        table = "mcp_servers.nixarchy-vm";
        canAppend = "${vmRegistration} can-append \"$conf\" ${section} ${toml}";
      }
    else
      mergeJson {
        inherit what file json;
        canMerge = "${vmRegistration} can-merge \"$conf\" ${section} ${json}";
      };
  # #773: off unless asked for, and taken back out when turned off again.
  aiMirrorMcp = osConfig.programs.nixarchy.aiMirror.mcp or false;
  # pi is installed only through programs.nixarchy.localAi.agents -- it has no
  # apps catalogue entry -- so that is the only predicate for "this machine has
  # pi". The pi writers below all use it.
  piOn = localAi.enable && builtins.elem "pi" localAi.agents;
  # pi only reads ~/.pi/agent/mcp.json from 0.99.2 onward; nixarchy's pin,
  # 0.87.1, does not. The two pi MCP writers gate on this rather than on piOn
  # alone, so they stay silent until nixpkgs' pi catches up (#1174).
  # `pkgs` here is this module's own argument, not the same instance as
  # modules/local-ai.nix's -- nixarchy does not set
  # `home-manager.useGlobalPkgs`, so home-manager builds its own pkgs rather
  # than reusing the NixOS side's. Both resolve against the same pinned
  # nixpkgs flake input and no overlay touches `pi-coding-agent`, so the
  # version read here agrees with what local-ai.nix installs.
  piMcp = piOn && lib.versionAtLeast pkgs.pi-coding-agent.version "0.99.2";
  # #1153: both halves of `or false`, for two different reasons. A standalone
  # home-manager user has no NixOS module to have set either option, same as
  # above. And `owe.enable` defaults to true on its OWN -- a module's option
  # defaults exist whether or not `programs.nixarchy.enable` turned the
  # feature on, since only the latter's `config = lib.mkIf cfg.enable { ... }`
  # is gated, never the option declarations -- so reading `owe.enable` alone
  # would switch owed, the package and the hook on for a machine where
  # nixarchy's NixOS side is off (Mode A) but this Home Manager module is on
  # regardless. ai-mirror's own package gate (`home.packages` below) already
  # reads `osConfig.programs.nixarchy.enable or false` for the same reason.
  # #1370: the GTK theme is the engine's to write, and a switch resets it unless the unit re-applies it.
  themeEngineGtk =
    (osConfig.programs.nixarchyThemeEngine.enable or false)
    && (osConfig.programs.nixarchyThemeEngine.targets.gtk or false);
  oweOn =
    (osConfig.programs.nixarchy.enable or false) && (osConfig.programs.nixarchy.owe.enable or false);
  # Through the overlay, like omarchyNvimConfig below and nixos.nix's
  # QML_IMPORT_PATH line: pkgs here carries no nixarchy overlay of its own
  # (modules/services/default.nix says why), so a plain `pkgs.owe` would fail
  # to resolve.
  owe = nixarchyPkgs.nixarchy-apps.owe;
  greeterSync = nixarchyPkgs.nixarchy-greeter-sync;

  # Render MCP configs directly through mcp-servers-nix's flavor transforms and
  # nixpkgs' formats rather than calling mcp-servers-nix.lib.mkConfig per agent:
  # mkConfig runs two pkgs.extend fixpoints and a full evalModules across every
  # server module on every call, while producing the exact same configFile drv.
  mcpFlavors = import "${inputs.mcp-servers-nix}/lib/flavors.nix" { inherit lib; };
  renderMcpConfig =
    {
      servers,
      flavor,
      fileName,
      format ? "json",
    }:
    let
      renderer = mcpFlavors.flavors.${flavor};
      rendered = lib.mapAttrs (
        name: server: renderer.renderServer name (mcpFlavors.normalizeServer server)
      ) servers;
      serverConfig = lib.mapAttrs (_: r: r.server) rendered;
      warnings = lib.concatMap (r: r.warnings) (lib.attrValues rendered);
      assertions = lib.concatMap (r: r.assertions) (lib.attrValues rendered);
      fmt = pkgs.formats.${format} { };
      generated = fmt.generate fileName (lib.setAttrByPath renderer.keys serverConfig);
    in
    lib.asserts.checkAssertWarn assertions warnings generated;

  aiMirrorServers = {
    ai-mirror = {
      command = "${inputs.ai-mirror.packages.${pkgs.stdenv.hostPlatform.system}.ai-mirror}/bin/ai-mirror";
      args = [ "mcp" ];
    };
  };
  aiMirrorConfig = args: renderMcpConfig ({ servers = aiMirrorServers; } // args);
  languageServer = osConfig.programs.nixarchy.languageServer or false;
  nixdSettings = osConfig.programs.nixarchy.nixdSettings or { };

  # The Nix IDE extension's half of the same settings, shared by VSCode and
  # Cursor because they are the same editor with two config directories.
  vscodeNixdSettings = pkgs.writeText "nixarchy-vscode-nixd.json" (
    builtins.toJSON {
      "nix.enableLanguageServer" = true;
      "nix.serverPath" = lib.getExe pkgs.nixd;
      "nix.serverSettings".nixd = nixdSettings;
      "nix.formatterPath" = lib.getExe pkgs.nixfmt;
    }
  );

  # Whether an app from the Install menu is actually selected. The editor
  # blocks below are gated on it so that nothing writes a configuration file
  # for an editor this machine does not have -- an orphan settings.json in
  # ~/.config/Cursor is indistinguishable, to the person who finds it, from
  # one they made themselves.
  appEnabled = name: osConfig.programs.nixarchy.apps.${name}.enable or false;
  keyringOn = osConfig.services.gnome.gnome-keyring.enable or false;
  superwhisperOff = (osConfig.programs.nixarchy.enable or false) && !(appEnabled "superwhisper");

  # Whether this machine declares a secret -- the predicate sops-nix itself
  # gates on, so the editor plugin below (#658) appears exactly when the
  # mechanism it drives is live and never on a machine that has none.
  secretsInUse = (osConfig.sops.secrets or { }) != { } || (osConfig.sops.templates or { }) != { };

  # The formatter the editor runs by name, read off the same nixd settings
  # the LSP formats with rather than spelled a second time: one answer to
  # "which formatter", and tests/options.nix runs it against the flake's own
  # `nix fmt` to prove they agree (#657).
  nixFormatter = baseNameOf (lib.head (nixdSettings.formatting.command or [ "nixfmt" ]));

  # The Install-menu agents LazyVim's sidekick extra can drive, each with the
  # <leader>a key it gets. Cloud, large, costs money -- <leader>o is the
  # local model, below.
  aiTools = {
    claude-code = {
      tool = "claude";
      key = "c";
      label = "Claude Code";
    };
    codex = {
      tool = "codex";
      key = "x";
      label = "Codex";
    };
    gemini-cli = {
      tool = "gemini";
      key = "g";
      label = "Gemini CLI";
    };
    opencode = {
      tool = "opencode";
      key = "o";
      label = "OpenCode";
    };
  };

  # Why: docs/internals/modules/home.md#neovim-specs-written-once-and-gated-on-what-was-se
  nvimSpecScript =
    {
      file,
      because,
      said,
      text,
    }:
    ''
      spec="${config.xdg.configHome}/nvim/lua/plugins/${file}"
      if [ -d "${config.xdg.configHome}/nvim/lua/plugins" ] && [ ! -e "$spec" ]; then
        run install -m 0644 ${pkgs.writeText "nixarchy-nvim-${file}" ''
          -- Written by nixarchy (${because}).
          -- Delete this file to be rid of it; nothing here rewrites it.
          ${text}''} "$spec"
        echo "nixarchy: ${said}"
      fi
    '';
  nvimSpec = args: lib.hm.dag.entryAfter [ "writeBoundary" ] (nvimSpecScript args);

  # LazyVim's own sidekick extra, imported from inside a spec file. Every AI
  # spec below imports it; lazy.nvim keeps one copy (Spec:import dedups by
  # module name). NES is off because it needs the Copilot language server,
  # which this machine does not have -- left on, every buffer reports it.
  sidekickSpec = ''
    { import = "lazyvim.plugins.extras.ai.sidekick" },
    {
      "folke/sidekick.nvim",
      opts = { nes = { enabled = false } },
  '';

  # One agent's spec: the extra, plus one <leader>a key for that tool.
  aiSpec =
    app:
    let
      t = aiTools.${app};
    in
    lib.mkIf (appEnabled app && cfg.neovim != "off") (nvimSpec {
      file = "nixarchy-ai-${app}.lua";
      because = "${t.label} is selected in the Install menu";
      said = "gave Neovim <leader>a${t.key} for ${t.label}";
      text = ''
        return {
          ${sidekickSpec}
            keys = {
              {
                "<leader>a${t.key}",
                function() require("sidekick.cli").toggle({ name = "${t.tool}", focus = true }) end,
                desc = "${t.label}",
              },
            },
          },
        }
      '';
    });

  # The MCP server declaration, in whichever shape the agent being written to
  # reads. mcp-servers-nix owns the shapes: `mcpServers` in JSON for Claude
  # Code, `mcp_servers` in TOML for Codex, `mcp` with the command as an array
  # and a `type` of "local" for opencode. Three files, one declaration, and no
  # chance of a key that one agent reads and the other two ignore.
  mcpServers = {
    # mcp-nixarchy, for #1166: a fork of mcp-nixos that also answers
    # from nixarchy's own options and manual. The server key stays
    # `nixos`, so tool names and permissions are unchanged.
    nixos = {
      command = lib.getExe inputs.mcp-nixarchy.packages.${pkgs.stdenv.hostPlatform.system}.mcp-nixarchy;
      args = [ ];
      env = { };
      headers = { };
    };
  };
  mcpConfig = args: renderMcpConfig ({ servers = mcpServers; } // args);

  # Merge a generated JSON fragment into a config file the user also owns.
  #
  # The same shape as nixarchyOpencodeProvider below it, and for the same
  # reasons: never a home-manager symlink, because these are files the agent
  # and the editor both write to at runtime and a read-only store path makes
  # them fail at the moment somebody clicks something; written to a temp file
  # and moved, so an interrupted activation cannot leave half a config.
  #
  # `.[0] * .[1]` -- jq's `*` is a RECURSIVE object merge, so every key the
  # file already had survives and only the ones named here are replaced. That
  # is the difference between adding a server and replacing somebody's agent
  # configuration.
  mergeJson =
    {
      what,
      file,
      json,
      canMerge ? null,
    }:
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      conf="${file}"
      if [[ -v DRY_RUN ]]; then
        echo "nixarchy: would merge ${what} into $conf"
      else
        run mkdir -p "$(dirname "$conf")"
        if [ -L "$conf" ]; then
          echo "nixarchy: $conf is a symlink; declare ${what} in Home Manager or make the file user-owned" >&2
        ${lib.optionalString (canMerge != null) ''
          elif [ -s "$conf" ] && ! ${canMerge}; then
            echo "nixarchy: leaving existing ${what} configuration in $conf"
        ''}
        else
          [ -s "$conf" ] || echo '{}' > "$conf"
          # Beside the file, so the mv is an atomic rename on one filesystem
          # rather than a copy from /tmp, and with the file's own mode rather
          # than mktemp's 0600 (#1276).
          tmp=$(${pkgs.coreutils}/bin/mktemp "$conf.XXXXXX")
          ${pkgs.coreutils}/bin/chmod --reference="$conf" "$tmp"
          if ${pkgs.jq}/bin/jq -s '.[0] * .[1]' "$conf" ${json} > "$tmp"; then
            run mv "$tmp" "$conf"
          else
            rm -f "$tmp"
            echo "nixarchy: $conf is not plain JSON; add ${what} manually or use valid JSON" >&2
          fi
        fi
      fi
    '';

  # #2368: Electron does not know XDG_CURRENT_DESKTOP=Hyprland, so VS Code
  # and Cursor need password-store in argv.json. That file is JSONC, which jq
  # (and so mergeJson) rejects: parse it as VS Code does, with whole-line
  # comments dropped, insert after the first `{`, and keep the result only
  # if it still parses with every key the file had.
  argvKeyring =
    { what, file }:
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      conf="${file}"
      argv_parse() {
        local s
        # $(…) drops NUL bytes, which would turn such a file into `{}`.
        ! ${pkgs.gnugrep}/bin/grep -qaP '\x00' "$1" || return 1
        s=$(${pkgs.gnused}/bin/sed '/^[[:space:]]*\/\//d' "$1") || return 1
        [ -n "''${s//[[:space:]]/}" ] || s='{}'
        # Exactly one object: `[] {}` is not an argv.json.
        ${pkgs.jq}/bin/jq -cse 'if length == 1 and (.[0] | type) == "object" then .[0] else empty end' <<<"$s" 2>/dev/null
      }
      if [ -L "$conf" ]; then
        echo "nixarchy: $conf is a symlink; add \"password-store\": \"gnome-libsecret\" for ${what} where it points" >&2
      elif [ -e "$conf" ] && [ ! -f "$conf" ]; then
        echo "nixarchy: $conf is not a regular file; add \"password-store\": \"gnome-libsecret\" for ${what} by hand" >&2
      elif [ -s "$conf" ] && ! argv_parse "$conf" >/dev/null; then
        echo "nixarchy: $conf is not JSON with whole-line comments; add \"password-store\": \"gnome-libsecret\" for ${what} by hand" >&2
      elif [ -s "$conf" ] && argv_parse "$conf" | ${pkgs.jq}/bin/jq -e 'has("password-store")' >/dev/null; then
        :
      elif [[ -v DRY_RUN ]]; then
        echo "nixarchy: would set password-store for ${what} in $conf"
      else
        run mkdir -p "$(dirname "$conf")"
        old='{}'
        [ ! -s "$conf" ] || old=$(argv_parse "$conf")
        tmp=$(${pkgs.coreutils}/bin/mktemp "$conf.XXXXXX")
        if [ "$old" != '{}' ]; then
          ${pkgs.gawk}/bin/awk '
            done || /^[[:space:]]*\/\// { print; next }
            {
              i = index($0, "{")
              if (i) { $0 = substr($0, 1, i) "\"password-store\": \"gnome-libsecret\"," substr($0, i + 1); done = 1 }
              print
            }' "$conf" >"$tmp"
        else
          {
            [ ! -e "$conf" ] || ${pkgs.gnused}/bin/sed -n '/^[[:space:]]*\/\//p' "$conf"
            echo '{ "password-store": "gnome-libsecret" }'
          } >"$tmp"
        fi
        # The mode last: a 0444 argv.json would make the temp unwritable above.
        if [ -e "$conf" ]; then
          ${pkgs.coreutils}/bin/chmod --reference="$conf" "$tmp"
        else
          ${pkgs.coreutils}/bin/chmod 0644 "$tmp"
        fi
        if argv_parse "$tmp" | ${pkgs.jq}/bin/jq -e --argjson old "$old" \
          '."password-store" == "gnome-libsecret" and (($old | keys) - keys == [])' >/dev/null; then
          run mv "$tmp" "$conf"
        else
          rm -f "$tmp"
          echo "nixarchy: could not add password-store to $conf safely; add \"password-store\": \"gnome-libsecret\" for ${what} by hand" >&2
        fi
      fi
    '';

  codexMcpRefresh = lib.getExe (pkgs.callPackage ../pkgs/codex-mcp-refresh.nix { });

  # The same job for the two TOML files, where there is no jq.
  #
  # Appending a table rather than merging one, which is safe TOML precisely
  # once: a second `[mcp_servers.nixos]` in the same file is a duplicate-key
  # error, so the guard is the point and not a nicety. Guarded on the table
  # header rather than on a marker comment of ours, because the thing that
  # must not be written twice is the table -- including when the user wrote
  # the first one themselves, in which case theirs is kept and nothing here
  # touches it. `programs` is the exception: a command that is a store path to
  # one of them is ours, and is moved to the current path (#2514).
  appendToml =
    {
      what,
      file,
      table,
      toml,
      canAppend ? null,
      programs ? [ ],
    }:
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      conf="${file}"
      if [[ -v DRY_RUN ]]; then
        echo "nixarchy: would add [${table}] to $conf"
      else
        run mkdir -p "$(dirname "$conf")"
        if [ -L "$conf" ]; then
          echo "nixarchy: $conf is a symlink; declare ${what} in Home Manager or make the file user-owned" >&2
        else
          [ -e "$conf" ] || : > "$conf"
          if ${
            if canAppend == null then
              "${pkgs.gnugrep}/bin/grep -qF '[${table}]' \"$conf\""
            else
              "! ${canAppend}"
          }; then
            ${
              if programs == [ ] then
                ''echo "nixarchy: $conf already declares [${table}]; leaving it alone"''
              else
                ''run ${codexMcpRefresh} "$conf" ${table} ${toml} ${toString programs}''
            }
          else
            {
              echo ""
              echo "# ${what} -- added by nixarchy. Delete this block to be rid of it;"
              echo "# programs.nixarchy in your configuration decides whether it comes back."
              ${pkgs.coreutils}/bin/cat ${toml}
            } >> "$conf"
          fi
        fi
      fi
    '';

  # Same shape as localAi just above: declared on the NixOS side
  # (modules/services/boxes.nix), because `machines` names containers that
  # should exist regardless of which user's home-manager config is reading
  # this file, and applied here because Home Manager's `programs.distrobox`
  # is a per-user option with nowhere else to be set. `enable = false` when
  # there is no osConfig, for the same reason localAi's does: a standalone
  # home-manager user has no NixOS module to have turned this on.
  boxes = {
    enable = false;
    machines = { };
  }
  // (osConfig.programs.nixarchy.services.boxes or { });

  # Through the overlay on *your* nixpkgs, for the same reason cfg.package's
  # default takes that route: inputs.self.packages is built from nixarchy's own
  # nixpkgs, and a second copy of anything in home.packages is a buildEnv
  # collision. This one carries no dependencies, but the rule is the rule and
  # the next person copying this line will be packaging something that does.
  omarchyNvimConfig = nixarchyPkgs.omarchy-nvim-config;

  # The GitLab pipelines panel as nixarchy installs it (#770): upstream's copy
  # plus `menu.managed`, which tells its menu.py that nixarchy owns the rows,
  # and the MIT notice from the source tree when upstream's package omits it.
  # The Nix skills as nixarchy installs them (#888), with the MIT notice carried
  # in from the source tree -- the package does not install it, and a tree
  # shipped on every machine has to say what licence it is under. Exactly what
  # gitlabPipelines below does, and for the same reason.
  # Not runCommandLocal, here and in the three plugins below: the package each one
  # copies is not in the cache, so every machine would have to build it.
  nixSkillsTree = pkgs.runCommand "nixarchy-nix-skills" { } ''
    cp -r ${inputs.nix-skills.packages.${pkgs.stdenv.hostPlatform.system}.default} $out
    chmod -R u+w $out
    [ -f $out/LICENSE ] || cp ${inputs.nix-skills}/LICENSE $out/LICENSE
  '';

  # Off takes them away at the next switch, which is what the relink's
  # share/nix-skills clean-up is for. `or false` because standalone Home
  # Manager has no osConfig (Mode A).
  nixSkills = osConfig.programs.nixarchy.nixSkills or false;

  gitlabPipelines = pkgs.runCommand "nixarchy-gltui" { } ''
    cp -r ${inputs.nixarchy-gltui.packages.${pkgs.stdenv.hostPlatform.system}.default} $out
    chmod -R u+w $out
    touch $out/menu.managed
    [ -f $out/LICENSE ] || cp ${inputs.nixarchy-gltui}/LICENSE $out/LICENSE
  '';

  # The GitHub Actions panel, the same way (#772): gltui is its fork.
  ghtui = inputs.nixarchy-ghtui.packages.${pkgs.stdenv.hostPlatform.system}.default;

  # The panel declares the tools its scripts invoke (nixarchy-ghtui#37), and
  # that list has to be read off the INPUT rather than off `githubActions`
  # below: `cp -r` makes a new derivation, and a new derivation has no
  # passthru, so `githubActions.runtimeDeps` is an evaluation error rather than
  # a list. Bound here because the cause and the reason are the same two lines
  # -- at the plugin entry, 1,500 lines down, it reads as naming the same
  # package twice for no visible reason.
  #
  # Ours used to repeat `gh python3 xdg-utils` by hand. The panel's copy is the
  # authoritative one: it knows what its own scripts call, and a tool it starts
  # calling that we do not ship is section 7's runtimeInputs failure -- a
  # command that is not there reads as a wrong answer, not a missing one.
  githubActionsDeps = ghtui.runtimeDeps;

  githubActions = pkgs.runCommand "nixarchy-ghtui" { } ''
    cp -r ${ghtui} $out
    chmod -R u+w $out
    touch $out/menu.managed
    [ -f $out/LICENSE ] || cp ${inputs.nixarchy-ghtui}/LICENSE $out/LICENSE
  '';

  # The Distrobox panel as nixarchy installs it (#766 PR D): upstream's copy with
  # its manifest's default templatesFile pointed at the file boxes.nix writes
  # from data/box-templates.nix. A default, not a setting: a path the user sets
  # in Setup > Plugins still wins, and nothing here writes shell.json.
  distroboxPanel = pkgs.runCommand "nixarchy-distrobox" { nativeBuildInputs = [ pkgs.jq ]; } ''
    cp -r ${inputs.nixarchy-distrobox.packages.${pkgs.stdenv.hostPlatform.system}.default} $out
    chmod -R u+w $out
    jq '.barWidget.defaults.templatesFile = "/etc/nixarchy/box-templates.ini"' \
      $out/manifest.json > manifest.json
    mv manifest.json $out/manifest.json
  '';

  # The herdr sessions widget as nixarchy installs it (#771). Upstream has no
  # flake, so this is the package: the plugin without its design documents, and
  # its scripts' `#!/bin/bash` pointed into the store -- they run by path, and
  # today that only works through envfs.
  herdrSessions = pkgs.runCommandLocal "nixarchy-herdr" { } ''
    cp -r ${inputs.nixarchy-herdr} $out
    chmod -R u+w $out
    rm -rf $out/intent $out/spec $out/plan $out/tests $out/preview.png \
      $out/docs $out/assets/*.png $out/assets/*.gif
    # Its key sheet names the plugin's own key; ours is SUPER + ALT + H (#2481).
    substituteInPlace $out/bin/herdr-menu-keys \
      --replace-fail "SUPER SHIFT + H            " "SUPER ALT + H              "
    chmod +x $out/bin/*
    patchShebangs $out/bin
    grep -q "Jankees van Woezik" $out/LICENSE && grep -q olafkfreund $out/LICENSE || {
      echo "nixarchy-herdr: LICENSE must keep both copyright holders" >&2
      exit 1
    }
  '';

  # Hyprforge (#1059): upstream (Aziz, MIT) has no flake, so it is packaged
  # here like herdr. MIT needs the notice to travel with the code.
  hyprforgePlugin = pkgs.runCommandLocal "nixarchy-hyprforge" { } ''
    cp -r ${inputs.nixarchy-hyprsettngs} $out
    chmod -R u+w $out
    rm -rf $out/test $out/preview.png $out/.github $out/.gitignore \
      $out/AGENTS.md $out/CLAUDE.md $out/devenv.* $out/flake.* $out/intent \
      $out/plan $out/skills $out/spec
    grep -q "Copyright (c) 2026 Aziz" $out/LICENSE || {
      echo "nixarchy-hyprforge: LICENSE must keep its copyright holder" >&2
      exit 1
    }
  '';

  # Omarchy's Neovim configuration, appended to the seed activation rather than
  # wrapped around it: this is a string the activation interpolates, so adding
  # it costs the diff it is worth instead of re-indenting three hundred lines
  # of unrelated shell.
  #
  # It runs after the first-run theme, on purpose -- the colourscheme link
  # points into the current theme, and that directory is what omarchy-theme-set
  # has just created.
  nvimActivation =
    let
      nvimDir = "${config.xdg.configHome}/nvim";
      themeLink = "${nvimDir}/lua/plugins/theme.lua";
      themeTarget = "${config.home.homeDirectory}/.local/state/omarchy/current/theme/neovim.lua";
    in
    lib.optionalString (cfg.neovim != "off") (
      ''
        # Seed only into nothing. `seed_dir` would already refuse to clobber a
        # file, but a half-seeded editor config is worse than none: LazyVim
        # reads every .lua under lua/plugins as a plugin spec, so dropping
        # Omarchy's into somebody else's configuration means their setup now
        # loads two specs it never asked for. All or nothing, and "nothing" is
        # the answer whenever the directory exists.
        if [ ! -e "${nvimDir}" ]; then
          run mkdir -p "${nvimDir}"
          run ${pkgs.coreutils}/bin/cp -rn --no-preserve=mode,ownership \
            "${omarchyNvimConfig}/share/omarchy-nvim"/. "${nvimDir}"/ \
            2>/dev/null || true
          echo "nixarchy: seeded Omarchy's Neovim config into ${nvimDir}"
        fi

        # The colourscheme link, which is the whole of Omarchy's Neovim
        # theming: every stock theme ships a neovim.lua and this is what reads
        # it. Upstream's own migrations set this same link, and
        # migrations/1785002349.sh will not touch the path unless it is already
        # a symlink -- so neither does this. A theme.lua somebody wrote is
        # theirs.
        if [ ! -e "${themeLink}" ] || [ -L "${themeLink}" ]; then
          run mkdir -p "$(dirname "${themeLink}")"
          run ln -snf "${themeTarget}" "${themeLink}"
        else
          echo "nixarchy: kept your ${themeLink}, so Omarchy themes will not drive Neovim"
        fi
      ''
      + lib.optionalString (cfg.neovim == "adopt") ''
        # What `adopt` adds: naming the collisions rather than leaving them to
        # be discovered. Both are configurations that work on their own and
        # quietly disagree once the link above exists -- two LazyVim specs
        # setting opts.colorscheme, or a Home-Manager-owned tree where the link
        # cannot be written at all.
        for f in colorscheme.lua colourscheme.lua; do
          if [ -e "${nvimDir}/lua/plugins/$f" ]; then
            echo "nixarchy: ${nvimDir}/lua/plugins/$f also sets a colourscheme; it and the Omarchy theme link will disagree"
          fi
        done
        if [ -L "${nvimDir}/init.lua" ] \
          && case "$(readlink "${nvimDir}/init.lua")" in /nix/store/*) true ;; *) false ;; esac; then
          echo "nixarchy: ${nvimDir} is managed by Home Manager; add the theme link there rather than here"
        fi
      ''
    );

  # Why: docs/internals/modules/home.md#the-default-plugins-are-on-from-the-first-login
  # Standalone Home Manager has no osConfig, so it resolves nothing (Mode A).
  resolvedDefaults = lib.filterAttrs (
    name: p:
    (osConfig.programs.nixarchy.enable or false) && p.gate && (cfg.defaultPlugins.${name} or true)
  ) cfg.defaultPluginSet;
  defaultIds = lib.mapAttrsToList (_: p: p.id) resolvedDefaults;
  defaultIdSet = builtins.listToAttrs (
    map (id: {
      name = id;
      value = true;
    }) defaultIds
  );
  # Installed is not turned on: nixarchy-menu stays off unless asked for (#1283).
  enableOnceIds = builtins.filter (
    id: !(id == "nixarchy.menu" && (osConfig.programs.nixarchy.menu.default or "omarchy") == "omarchy")
  ) defaultIds;

  # Why: docs/internals/modules/home.md#each-declared-plugin-checked-at-build-time-against
  validatedPlugins = lib.mapAttrs (
    name: plugin:
    pkgs.runCommandLocal "nixarchy-plugin-${name}"
      {
        nativeBuildInputs = [
          pkgs.jq
          pkgs.findutils
        ];
      }
      ''
        src=${plugin.src}
        if [ ! -f "$src/manifest.json" ]; then
          echo "programs.nixarchy.plugins.${name}: no manifest.json in $src." >&2
          echo "An Omarchy plugin is a directory with a manifest.json at its root." >&2
          exit 1
        fi

        # PATH so the script finds the tools it shells out to; OMARCHY_PATH
        # because everything in bin/ resolves through it.
        export OMARCHY_PATH=${omarchyPath}
        export PATH=${
          lib.makeBinPath [
            pkgs.jq
            pkgs.bash
            pkgs.coreutils
            pkgs.findutils
            pkgs.gnugrep
            pkgs.gnused
          ]
        }:$PATH
        if ! ${omarchyPath}/bin/omarchy-plugin-validate "$src"; then
          echo "" >&2
          echo "programs.nixarchy.plugins.${name} would not load." >&2
          exit 1
        fi

        # Why: docs/internals/modules/home.md#a-plugin-that-shells-out-to-pacman-fails-the-rebui
        hits=$(
          find "$src" -type f \( -name '*.qml' -o -name '*.js' -o -name '*.sh' -o -name '*.bash' \) -print0 |
            xargs -0 -r grep -nHE '\bpacman\b|\byay\b' |
            grep -vE ':[0-9]+:[[:space:]]*(//|#)' || true
        )
        if [ -n "$hits" ]; then
          echo "" >&2
          echo "programs.nixarchy.plugins.${name} runs pacman or yay:" >&2
          printf '%s\n' "$hits" | sed "s|^$src/|  |" >&2
          echo "" >&2
          echo "Neither exists on NixOS, so this plugin would install, appear in" >&2
          echo "the bar, and fail the first time it is used. Packages come from" >&2
          echo "the Install menu or your configuration here; a plugin cannot" >&2
          echo "install its own." >&2
          echo "" >&2
          echo "If the plugin only MENTIONS them in prose, move that to a" >&2
          echo "whole-line comment -- this ignores those." >&2
          exit 1
        fi

        id=$(jq -r '.id' "$src/manifest.json")
        ${lib.optionalString (defaultIdSet ? ${name}) ''
          # A default is named by id in menu rows and binds, so a pin that
          # renames it must fail here, not leave those rows opening nothing.
          if [ "$id" != ${lib.escapeShellArg name} ]; then
            echo "default plugin ${name}: its manifest.json now says id '$id'." >&2
            echo "Menu rows and key binds name it '${name}'; update them with the pin." >&2
            exit 1
          fi
        ''}
        mkdir -p $out
        echo -n "$id" > $out/id
        # The version we ship, for #959: when a real directory shadows this
        # plugin, activation records ours beside the id so nixarchy-doctor can
        # say "yours is 0.2.0, ours is 0.3.0". Not a commit -- there is none
        # here. `src` is a store path; the revision lives in the flake lock and
        # reaching it would mean threading inputs.<name>.rev through every
        # plugin. The manifest version is on both sides already, needs no git,
        # and is exactly what the herdr case turned on.
        jq -r '.version // "?"' "$src/manifest.json" | tr -d '\n' > $out/version
        ln -s "$src" $out/plugin
      ''
  ) cfg.plugins;
in
{
  # Names this file as "declared in" (#1166). Here, not as an imports wrap in
  # flake.nix: an extra import level reorders list merges (free-space, #1176).
  _file = ./home.nix;

  # Nixi: the guide that should come with nixarchy -- since 0.10 (#709) an
  # Omarchy overlay card with a hands-on tour, a manual search grounded in this
  # machine, and an AI tutor (Claude Code by default). No server, no port.
  #
  # Imported unconditionally, and TURNED ON for every nixarchy desktop below.
  # Upstream's whole config is `lib.mkIf cfg.enable`, so `false` really does
  # leave nothing behind -- no timer, no plugin, no activation step, no
  # package. That is the half tests/options.nix
  # spends most of its nixi cases on, because with a default of `true` it is
  # the half nobody exercises on purpose.
  #
  # No option of nixarchy's own wrapping it, which is data/services.nix's
  # "plain" rule applied one directory over: `services.nixi.enable = false`
  # is one line, it is the line nixi's own documentation shows, and a
  # `programs.nixarchy.services.nixi` alias would be a second name for one
  # switch plus RFC 42's staleness problem. What a default-on bundle owes the
  # user is not a second option but a findable answer, so the README feature
  # table and docs/manual/getting-started.md both say it is on and both show
  # the line that turns it off.
  #
  # It is also why no row was added to data/services.nix. That catalogue
  # generates ~/.config/nixarchy/services.nix, which is a NixOS file; nixi is
  # a home-manager module and there is no NixOS option for a row to write.
  imports = [
    inputs.nixi.homeModules.default
    # Voice (#774). Imported on every machine, enabled on none: its options
    # default off upstream, so this costs an evaluation and nothing else until
    # somebody picks Voice out of Install > Search and their own flake sets
    # programs.omarchy-voice.enable. It is deliberately NOT in
    # defaultPluginSet -- about a gigabyte with whisper and the Piper models,
    # which are in the package, so an off switch would not shrink anything.
    inputs.nixarchy-voice.homeModules.default
  ];

  options.programs.nixarchy = {
    enable = lib.mkEnableOption "the Omarchy user session";

    package = lib.mkOption {
      type = lib.types.package;
      # From *your* nixpkgs through this flake's overlay, for the same reason
      # the NixOS module does it: inputs.self.packages is built from
      # nixarchy's own nixpkgs, so its ~80 runtime dependencies are a second
      # copy of packages you may already have. home.packages is exactly where
      # that surfaces -- buildEnv refuses a profile holding two builds of the
      # same tesseract, and says so in a way that looks like a nix bug.
      default = nixarchyPkgs.omarchy;
      defaultText = lib.literalExpression "(nixarchy.lib.overlayPkgs pkgs).omarchy";
      description = "The vendored Omarchy tree providing OMARCHY_PATH.";
    };

    neovim = lib.mkOption {
      type = lib.types.enum [
        "theme-only"
        "adopt"
        "off"
      ];
      default = "theme-only";
      description = ''
        What to do about Omarchy's Neovim configuration, which on Arch arrives
        as the `omarchy-nvim` package.

        Neovim itself is installed either way -- it is one of the omarchy
        package's runtime dependencies, as it is one of upstream's base
        packages. This is only about `~/.config/nvim`, which is yours.

        `theme-only` (the default) links Neovim's colourscheme to the Omarchy
        theme, and seeds the rest of the configuration only when there is no
        `~/.config/nvim` at all. On a machine that has never had Neovim
        configured -- a fresh install -- that is the whole Omarchy setup. On a
        machine that already has one, it is one file added and nothing touched.

        `adopt` is the same, except it says out loud what it did not do, so a
        configuration that was kept rather than replaced is visible rather than
        silently ignored.

        `off` leaves `~/.config/nvim` alone entirely, including the theme link.

        Nothing here ever overwrites a file you wrote. There is no setting that
        does: an editor configuration is not this module's to replace.
      '';
    };

    neovimSpecs = lib.mkOption {
      type = lib.types.attrsOf lib.types.lines;
      default = { };
      example = lib.literalExpression ''
        {
          codecompanion = '''
            return {
              {
                "olimorris/codecompanion.nvim",
                opts = { adapters = { http = { ollama = { url = vim.env.OLLAMA_ENDPOINT } } } },
              },
            }
          ''';
        }
      '';
      description = ''
        LazyVim plugin specs of your own, one file each under
        `~/.config/nvim/lua/plugins/<name>.lua`.

        For a plugin nixarchy does not ship -- a different AI plugin, a
        language extra -- declared in your configuration rather than dropped
        into the tree by hand. Each is written the way every generated spec
        here is: once, only when the file does not exist, and never over a
        file you wrote. Delete the file and it is gone until you change the
        text here; nothing rewrites it behind you.

        `OLLAMA_ENDPOINT` is in the session environment when
        `programs.nixarchy.localAi` is on, so a plugin that reads it follows
        the local model to wherever it actually listens.
      '';
    };

    defaultTheme = lib.mkOption {
      type = lib.types.str;
      default = "tokyo-night";
      description = "Theme applied on first login only. Switchable at runtime afterwards.";
    };

    # Why: docs/internals/modules/home.md#declares-which-plugins-are-present-and-deliberatel
    plugins = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options.src = lib.mkOption {
            type = lib.types.path;
            description = ''
              A directory containing the plugin's manifest.json -- a flake
              input, a fetchgit, or a path in your own configuration.
            '';
          };
        }
      );
      default = { };
      example = lib.literalExpression ''
        {
          omteleprompt.src = pkgs.fetchgit {
            url = "https://github.com/seyhunak/omteleprompt.git";
            rev = "9a35865220a0c9d65132329e446a84c466545110";
            hash = "sha256-KJM/AC1DnPwob40lo39Rlk9qkyKTI++bss1wPIcGsTs=";
          };
        }
      '';
      description = ''
        Omarchy shell plugins to install declaratively.

        Each is symlinked into ~/.config/omarchy/plugins under the id from its
        own manifest.json, which is the name the shell and every omarchy-plugin-*
        command already use. Validated at build time against the same schema the
        shell enforces, so a broken manifest fails the rebuild rather than
        quietly failing to load after you log in.

        This installs a plugin; it does not enable it. Enable it once from
        Setup > Plugins or with `omarchy plugin enable <id>` and that choice
        persists, because the shell records it in shell.json rather than in the
        plugin folder. `omarchy plugin add` still works alongside this for
        anything you would rather not pin.

        The exception is nixarchy's own default plugins
        (`programs.nixarchy.defaultPlugins`), which are also turned on, once.
      '';
    };

    defaultPlugins = lib.mkOption {
      type = lib.types.attrsOf lib.types.bool;
      default = {
        pkg = true;
        flatsnap = true;
        gitlab = true;
        github = true;
        herdr = true;
        podman = true;
        gliff-manager = true;
        distrobox = true;
        microvm = true;
        devenv = true;
        plugin-browser = true;
        omatheme = true;
      };
      example = lib.literalExpression "{ podman = false; }";
      description = ''
        nixarchy's own shell plugins, installed and turned on for you: the
        package manager, GitLab pipelines, GitHub Actions and herdr panels
        always, podman when podman is on, `gliff-manager` (Gliff-Manager, the
        gliff machines panel) wherever nixarchy installs gliff (`preinstalls`,
        unless gliff is in `preinstallsExclude`), distrobox when
        Boxes is on,
        microvms always, dev environments when the devenv service is on, and
        the Plugin Browser (Setup > Plugins > Add Plugin), `menu`
        (nixarchy-menu, installed but turned on only when
        `programs.nixarchy.menu.default = "nixarchy"`; `false` removes it)
        and `hyprforge` (Hyprforge, a Hyprland settings studio) always. A
        name left out counts as on: installed and, for all but the menu,
        turned on.

        Each is turned on once, at the first login that has it, and a marker
        in ~/.local/state/nixarchy/enabled-once records that. Turn one off in
        Setup > Plugins and it stays off. Setting a name to `false` here stops
        nixarchy installing and enabling it; it never edits your shell.json,
        so a plugin you already have on stays on until you turn it off there.
      '';
    };

    # The defaults' sources, by the name `defaultPlugins` uses. Filled in by
    # the PRs that add each plugin's input; tests put a fixture here.
    defaultPluginSet = lib.mkOption {
      internal = true;
      # Keeps its sub-options out of options.json, which internal alone does not (#2326);
      # "shallow", not false, so it stays a known option for checks.doc-options.
      visible = "shallow";
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            id = lib.mkOption { type = lib.types.str; };
            src = lib.mkOption { type = lib.types.path; };
            gate = lib.mkOption {
              type = lib.types.bool;
              default = true;
            };
            # Runtime tools the plugin shells out to (glab, gh, ...), on the
            # session PATH wherever the plugin itself is installed (#770).
            packages = lib.mkOption {
              type = lib.types.listOf lib.types.package;
              default = [ ];
            };
            # The bar section `omarchy-plugin-enable` is given. "" gives none,
            # so a clone of a first-party plugin (clonedFrom) takes that
            # plugin's own bar slot instead of moving to the right (#946).
            placement = lib.mkOption {
              type = lib.types.str;
              default = "right";
            };
            # The id this default had before; its once-marker and on/off state
            # move to `id` once (#1391).
            renamedFrom = lib.mkOption {
              type = lib.types.str;
              default = "";
            };
          };
        }
      );
      default = { };
    };

    # The build-time validation of each declared plugin, exposed so
    # tests/options.nix can assert that a bad one fails to build.
    pluginChecks = lib.mkOption {
      internal = true;
      readOnly = true;
      type = lib.types.attrsOf lib.types.package;
      default = validatedPlugins;
    };

  };

  config = lib.mkIf cfg.enable {

    # THE ONE LINE. The guide ships on, and this is where that is decided:
    # `false` here takes it off every nixarchy desktop, and mkDefault means a
    # user's own `services.nixi.enable = false` outranks us without needing
    # mkForce -- which is the whole reason a default-on bundle is allowed to
    # be a default at all.
    #
    # On rather than off is a change to machines that already exist: a desktop
    # that rebuilds after this gains a guide it did not ask for. That is the
    # maintainer's call, taken deliberately -- a guide nobody has to discover
    # is the difference between a beginner's desktop and a desktop for people
    # who already know. What it owes in return is that the answer be findable
    # without reading this file, so the README feature table and
    # docs/manual/getting-started.md both name it and both show the one line
    # above.
    # One `services` block, not three keys: statix refuses a third top-level
    # `services.*` assignment as a repeated key, exactly as the `programs`
    # block below records for itself. #942's voxtype bridge is the third, so
    # nixi's two fold together here rather than the new one landing a thousand
    # lines from the option it bridges.
    services = {
      nixi = {
        enable = lib.mkDefault true;
        # Nixi's menu search merges rows with the stock menu's patched file (#1314).
        package = lib.mkDefault (
          let
            stock = inputs.nixi.packages.${pkgs.stdenv.hostPlatform.system}.nixi.override {
              omarchySrc = menuModelSrc;
            };
            # Quattro 237a63e gave matchesQuery two more arguments; with the old
            # three, nixi finds no menu row (#2281). Drop when nixi calls both.
            base = stock.overrideAttrs (old: {
              postPatch = (old.postPatch or "") + ''
                substituteInPlace MenuSearch.qml --replace-fail \
                  'MenuModel.matchesQuery(entry, text, visible)' \
                  '(MenuModel.matchesQuery.length > 3 ? MenuModel.matchesQuery(root.items, entry, text, visible, "root") : MenuModel.matchesQuery(entry, text, visible))'
              '';
            });
            # nixi pins pkgs.codex-acp over any codexAcp we pass, so re-point its override (#1722).
            carry = import ../pkgs/cargo-system-libs.nix {
              inherit lib;
              prev = pkgs;
            };
            acp = carry.packages.codex-acp;
          in
          if (carry.status.codex or "") != "needed" then
            base
          else
            lib.makeOverridable (
              a: base.override (a // lib.optionalAttrs ((a.codexAcp or null) != null) { codexAcp = acp; })
            ) { }
        );
        # Off unless the user enables it; nixi pins its bridge into this package.
        companion.package =
          lib.mkDefault
            inputs.nixi-companion.packages.${pkgs.stdenv.hostPlatform.system}.default;
      };

      # The one nixi default nixarchy DOES change, and the only one it needs to.
      #
      # Upstream's default is `lib.optional (pkgs.config.allowUnfree or false)
      # "claude" ++ [ "codex" ]` -- conditional on a flag modules/nixos.nix sets,
      # so the agent set moved with allowUnfree and nobody ever chose it. That is
      # how claude-agent-acp, and the unfree claude-code under it, arrived in
      # every system closure: 650 MiB nobody asked for, in every installed
      # machine and in a public cache (#725).
      #
      # Named rather than inherited, so the set is a property of nixarchy instead
      # of a side effect. opencode is added because it speaks ACP itself and pins
      # no adapter at all; codex is Apache-2.0 (data/apps.nix); claude stays by
      # decision, its 650 MiB and its licence consequence accepted in #725's spec.
      #
      # Plain assignment, not mkDefault: a list is a merging type, and mkDefault
      # on one is dropped whole the moment a user adds an element (AGENTS.md 7).
      # A user naming their own agents concatenates with these, which is right --
      # their machine, their adapters.
      #
      # claude keeps upstream's allowUnfree guard, and it is a guard rather than a
      # defaulting trick: nixi forces pkgs.claude-agent-acp whenever "claude" is
      # in this list, and BOTH that adapter and claude-code throw under
      # allowUnfree = false. An unconditional list is an evaluation failure on
      # every machine that sets programs.nixarchy.allowUnfree = false -- measured,
      # not guessed. nixarchy allows unfree by default, so the default machine
      # gets all three.
      # claude is pinned where this machine actually USES claude, not wherever
      # unfree happens to be allowed.
      #
      # The person this condition exists for is the menu-chooser. Picking Claude
      # from Install runs omarchy-default-agent, which writes `claude` into
      # ~/.config/omarchy/defaults/agent AND adds claude-code to
      # ~/.config/nixarchy/apps.nix through nixarchy-pkg-add. nixi reads that
      # defaults file and treats the name as an EXPLICIT choice -- its fallback
      # (nixi-nixarchy#13) deliberately does not override one -- so a machine
      # whose user chose Claude and no longer has claude-agent-acp gets an error
      # at SUPER+H, not a different agent. Keying on the apps entry keeps them
      # working with no action from them at all (#731).
      #
      # Keying on allowUnfree instead, as this did, put claude-agent-acp and the
      # unfree claude-code -- 651 MiB, 42% of a public 5 GB cache, for two
      # packages that are FETCHED rather than built -- into every closure CI
      # pushes, including two that never wanted them.
      #
      # Both halves are needed: appEnabled catches the menu, defaultAgent catches
      # the declarative user, whose modules/apps.nix mapping installs claude-code
      # without going through the apps catalogue at all.
      #
      # It cannot pin an adapter on a machine that refuses unfree: claude-code is
      # `unfree = true` in data/apps.nix, so it cannot be enabled there, and
      # defaultAgent = "claude" already fails to evaluate with nixpkgs' own
      # message naming the package (modules/apps.nix).
      nixi.agents = [
        "opencode"
        "codex"
      ]
      ++ lib.optional (appEnabled "claude-code" || defaultAgent == "claude") "claude";
    }
    // lib.optionalAttrs (options.services ? voxtype) {
      # #942. Dictation's bridge, behind a NAME guard rather than a value one.
      #
      # home-manager's services.voxtype exists on unstable and NOT on
      # release-26.05, which checks.stable-eval evaluates against. A definition
      # for an option that does not exist is an evaluation ERROR, and guarding
      # the VALUE does not help: the module system attaches the definition to
      # the path and then rejects the path, printing `condition = true` while
      # it does so. Measured -- this is what stable-eval failed with before the
      # guard, and the same shape as `options.services.ollama ? modelsDir` in
      # modules/local-ai.nix and the `pkgs ? hyprland-preview-share-picker`
      # guard in modules/nixos.nix. Prefer what unstable has, so nothing
      # changes for the people on it.
      voxtype = {
        enable = lib.mkDefault (osConfig.programs.nixarchy.dictation.enable or false);

        # Plain assignment, not mkDefault: a list is a merging type, and
        # mkDefault on one silently drops the whole contribution the moment a
        # user adds an element. See the header of modules/services/default.nix.
        loadModels = [ "base.en" ];

        # Makes the module pull in wtype and wl-clipboard, which are how the
        # transcription reaches the focused window -- a daemon that runs and
        # cannot type is this issue's own failure wearing a different hat.
        wayland.display = lib.mkDefault "$WAYLAND_DISPLAY";

        # `settings` is deliberately NOT set. The module writes it through
        # xdg.configFile -- a read-only store symlink -- and our own
        # omarchy-voxtype-config, which the bar's Dictation indicator runs on
        # click, calls `voxtype configure` against that same path, as does
        # `voxtype config set`. A symlink breaks both. The option is
        # `mkIf (settings != { })`, so leaving it unset writes nothing and the
        # seed below supplies the file instead.
      };
    };

    # And the three defaults nixarchy deliberately does NOT change.
    #
    # `autoEnable` is true upstream and stays true here, and it is the one
    # exception to the rule programs.nixarchy.plugins above keeps (and
    # tests/plugin.nix asserts): an installed plugin is not an enabled one.
    # Nixi's card is turned on for you, ONCE, on the first activation -- nixi
    # adds it to shell.json and leaves a marker, so turning it off in Setup >
    # Plugins sticks. Decided for #709, for a measured reason: the shell
    # accepts a toggle for a plugin that is not enabled and does nothing, with
    # exit status 0, so an installed-but-off card meant the snowflake and
    # `nixi` silently did nothing. nixi writes that file, never nixarchy,
    # and tests/options.nix fails (nixiEnablesCard) if a bump drops it.
    #
    # `barWidget.enable` is true upstream, and stays true here: the snowflake
    # is a second small plugin beside the card (Omarchy gives a third-party
    # plugin a bar widget or an overlay, never both), turned on with it.
    #
    # `menuEntry.enable` is false upstream and stays false, and #220 does not
    # change that. Nixi declines the Omarchy menu extension because owning it
    # means owning the whole file -- and #220 is nixarchy getting OUT of that
    # file for exactly the same reason, so that upstream's merge and
    # third-party plugins can have it (shell/plugins/README.md tells plugins to
    # write it). Handing it straight to a different Nix-managed writer would
    # spend the freedom the moment it arrived. Today it is worse than
    # unnecessary: nixarchy's own activation still relinks that path, so
    # turning nixi's menu entry on before #220 lands does nothing at all, in
    # silence. Nixi does not need the row either way -- the bar button and
    # `nixi` are its front doors.
    #
    # The default above sharpens this rather than softening it: nixi is now on
    # everywhere, so a future nixi that starts managing menu rows would be
    # managing them on every nixarchy machine. Whoever bumps the pin should
    # re-read this comment, and tests/options.nix fails if that default moves.

    # Why: docs/internals/modules/home.md#omarchys-desktop-is-its-hyprland-config
    warnings =
      let
        ownsHyprConfig =
          (config.wayland.windowManager.hyprland.enable or false)
          || lib.any (n: lib.hasPrefix "hypr/" n) (lib.attrNames config.xdg.configFile);

        # Why: docs/internals/modules/home.md#whether-there-is-an-omarchy-session-entry-to-log-i
        hasOmarchySession =
          (osConfig.programs.nixarchy.enable or false) && (osConfig.programs.nixarchy.session or true);

        # `or` does not catch a null value, so the wake word is bound and tested.
        bothWake =
          config.services.nixi.companion.enable
          && (config.programs.omarchy-voice.enable or false)
          && (
            let
              w = config.programs.omarchy-voice.settings.ears.wake_word or null;
            in
            w != null && w != ""
          );
      in
      lib.optional (ownsHyprConfig && !hasOmarchySession) ''
        nixarchy: ~/.config/hypr is already managed by Home Manager
        (wayland.windowManager.hyprland, or an xdg.configFile "hypr/..." entry).

        Omarchy's hyprland.lua is therefore NOT installed -- the seed never
        overwrites a file you own -- so nothing in ~/.config/hypr loads
        Omarchy's bar or its keybindings.

        There is also no "Omarchy" session entry to log into, because
        programs.nixarchy.session is off. Between the two, this configuration
        gets Omarchy's applications and menus but never its desktop.

        Turn programs.nixarchy.session back on. It registers a session that
        runs Hyprland against Omarchy's own hyprland.lua with --config, so it
        needs nothing in ~/.config/hypr, and both desktops work: yours stays
        yours, Omarchy's is Omarchy's.
      ''
      # The dictation daemon comes from home-manager's services.voxtype, which
      # release-26.05 does not have. Without this the option would accept the
      # value and produce nothing -- which is the defect #942 exists to fix.
      ++
        lib.optional
          ((osConfig.programs.nixarchy.dictation.enable or false) && !(options.services ? voxtype))
          ''
            nixarchy: programs.nixarchy.dictation is on, and this Home Manager
            has no services.voxtype -- it arrived after release-26.05.

            voxtype is on PATH, but nothing starts the daemon, downloads the
            whisper model or seeds the config, so Alt+Space and Right Alt
            do nothing.

            Follow home-manager's unstable branch (see the manual's "Stable or
            unstable"), or turn programs.nixarchy.dictation off.
          ''
      ++ lib.optional bothWake ''
        nixarchy: Oma and Nixi's companion are both listening for a wake word.

        That is two idle microphones and two speech-to-text models, and the
        companion listens for its own word by default (from its config.json).
        They share one floor, so only one speaks at a time and each ignores
        what it hears during the other's turn -- but both still listen.

        If you want one voice, turn off programs.omarchy-voice's
        ears.wake_word or services.nixi.companion.enable. The manual's
        "Both voices on one desktop" has the rest.
      '';

    home = {
      # The runtime dependencies go in only when the NixOS module is not
      # already providing them. Listing them in both places is not merely
      # redundant, it is what turns a package you have overridden into a
      # broken rebuild: home.packages and environment.systemPackages are
      # different profiles, and buildEnv refuses a profile holding two builds
      # of the same program. A config carrying its own
      # `pkgs.tesseract.override { ... }` collided with the stock one here,
      # and said so as "two given paths contain a conflicting subpath" naming
      # the same version twice.
      packages = [
        # nixarchy-voice's omarchy-voice wins over quattro's own when it is on (#2200).
        (if config.programs.omarchy-voice.enable or false then lib.lowPrio cfg.package else cfg.package)
      ]
      ++ lib.optionals (!(osConfig.programs.nixarchy.enable or false)) cfg.package.passthru.runtimeDeps
      # lowPrio, because these arrive without being asked for: the default
      # plugins are on from the first login, and their runtime tools are
      # ordinary things a user may already keep -- gh, glab, jq, python3. A
      # user's own `python3.withPackages` beside a panel's bare python3 is two
      # interpreters in one profile, which buildEnv refuses over bin/idle3;
      # home-manager-path fails and the whole closure with it, naming idle3 and
      # nothing of ours (#809). Whatever the user installed themselves wins.
      ++ map lib.lowPrio (lib.concatMap (p: p.packages) (lib.attrValues resolvedDefaults))
      # ai-mirror on every nixarchy machine, whether or not its widget is on
      # (#773): the seeded kill switch runs it. lowPrio for #809's reason -- a
      # user who installs it through its own module keeps theirs.
      ++ lib.optional (osConfig.programs.nixarchy.enable or false) (
        lib.lowPrio inputs.ai-mirror.packages.${pkgs.stdenv.hostPlatform.system}.ai-mirror
      )
      # #1153: owed, the renderer and the owe CLI, only when the NixOS module
      # turned the option on. Inert (owe = osConfig... or false) on standalone
      # home-manager, exactly like ai-mirror above.
      ++ lib.optionals vmMcp (
        map (client: pkgs.callPackage ../pkgs/microvm-mcp-launcher.nix { inherit client; }) vmClients
      )
      ++ lib.optional oweOn owe;

      sessionVariables.OMARCHY_PATH = omarchyPath;

      # The cursor theme ai-mirror's widget switches to while an agent holds
      # control (ai-mirror#78). Wherever we install that widget; a user on
      # ai-mirror's own module gets the theme from it, like the widget (#710).
      file.".local/share/icons/ai-mirror-agent" =
        lib.mkIf (cfg.defaultPlugins.ai-mirror && !(config.programs.ai-mirror.enable or false))
          {
            source = "${
              inputs.ai-mirror.packages.${pkgs.stdenv.hostPlatform.system}.cursor
            }/share/icons/ai-mirror-agent";
          };

      # Same reason as the NixOS module's copy: upstream's default screenshot
      # editor, tensaku-edit, is not in nixpkgs, so the Edit on the screenshot
      # notification was dead (#204). Set here too because this module is also
      # usable standalone, without programs.nixarchy.
      sessionVariables.OMARCHY_SCREENSHOT_EDITOR = lib.mkDefault "satty-edit";

      # Seed, don't manage: these files are copied, never symlinked. Omarchy
      # expects the user to edit ~/.config/hypr/*.lua by hand and rewrites
      # ~/.local/state/omarchy at runtime, both of which Home Manager's
      # read-only store symlinks would break. Existing files are never
      # overwritten.
      activation.nixarchySeed = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
                seed_dir() {
                  local src="$1" dest="$2"
                  [ -d "$src" ] || return 0
                  run mkdir -p "$dest"
                  # --update=none: a file the user has edited is theirs, not ours.
                  # A real failure (a full disk, a directory they cannot write)
                  # is reported, not swallowed -- and does not stop the others.
                  run ${pkgs.coreutils}/bin/cp -r --update=none --no-preserve=mode,ownership \
                    "$src"/. "$dest"/ ||
                    echo "nixarchy: could not seed $dest from $src; see the error above" >&2
                }

                # One shipped default, under a name of our choosing. A plain `cp -n` is
                # not enough on its own: the sources are store paths, and a branding
                # file that lands r--r--r-- is one the user cannot edit, which is the
                # entire point of the two of them.
                seed_file() {
                  local src="$1" dest="$2"
                  [ -f "$src" ] || return 0
                  if [ ! -e "$dest" ]; then
                    run mkdir -p "$(dirname "$dest")"
                    run ${pkgs.coreutils}/bin/cp --no-preserve=mode,ownership "$src" "$dest"
                  fi
                }

                # Report what was kept rather than replaced. Without this the seed is
                # silent about the one case that matters -- a hyprland.lua owned by
                # something else, which leaves Omarchy's session files unread.
                note_kept() {
                  local src="$1" dest="$2" f
                  [ -d "$src" ] || return 0
                  for f in "$src"/*; do
                    [ -f "$f" ] || continue
                    if [ -e "$dest/$(basename "$f")" ] \
                      && ! ${pkgs.diffutils}/bin/diff -q \
                        "$f" "$dest/$(basename "$f")" >/dev/null 2>&1; then
                      echo "nixarchy: kept your $dest/$(basename "$f"), not Omarchy's"
                    fi
                  done
                }

                # The whole of config/, not a chosen two of it. Upstream's own docs
                # point at ~/.config/foot/foot.ini and ~/.config/starship.toml, and
                # omarchy-theme-set-foot, btop's color_theme and the tmux keybindings
                # all read from ~/.config -- so seeding only hypr and omarchy left
                # starship on its stock prompt, tmux without Omarchy's prefix and
                # keybindings, and foot and btop unthemed.
                # #1342: hold the mimeapps list until login
                # A 4.0.4 session that finds this list at a switch resolves links to the launcher itself.
                mimeapps_absent=
                if [ ! -e "${config.xdg.configHome}/hyprland-mimeapps.list" ] && [ ! -L "${config.xdg.configHome}/hyprland-mimeapps.list" ]; then
                  mimeapps_absent=1
                fi
                fresh_shell=
                if [ ! -e "${config.xdg.configHome}/omarchy/shell.json" ] \
                  && [ ! -L "${config.xdg.configHome}/omarchy/shell.json" ]; then
                  fresh_shell=1
                fi
                seed_dir "${omarchyPath}/config" "${config.xdg.configHome}"
                ${lib.optionalString (osConfig.programs.nixarchy.enable or false) ''
                  run ${pkgs.bash}/bin/bash ${./file-chooser.sh} \
                    ${lib.escapeShellArg "${config.xdg.configHome}/xdg-desktop-portal/hyprland-portals.conf"} \
                    ${lib.escapeShellArg "${config.home.homeDirectory}/.local/state/nixarchy/file-chooser"} \
                    ${lib.escapeShellArg chooserPreference}
                ''}
                if [ -n "$fresh_shell" ] && [ -e "${config.xdg.configHome}/omarchy/shell.json" ]; then
                  migration_state="${config.home.homeDirectory}/.local/state/omarchy/migrations"
                  run mkdir -p "$migration_state"
                  for id in 1790042972 1791968925 1791969355; do
                    run touch "$migration_state/$id.sh"
                  done
                  while IFS=$'\t' read -r id script; do
                    [ -n "$id" ] && [ -n "$script" ] || continue
                    run touch "$migration_state/$id.sh"
                  done < ${cfg.package.passthru.userMigrations}/list
                fi
                if [ -n "$mimeapps_absent" ] && [ -e "${config.xdg.configHome}/hyprland-mimeapps.list" ]; then
                  run rm -f "${config.xdg.configHome}/hyprland-mimeapps.list"
                  echo "nixarchy: hyprland-mimeapps.list is seeded at your next login (#1342)"
                fi
                note_kept "${omarchyPath}/config/hypr" "${config.xdg.configHome}/hypr"

                # And say, once, which session to pick.
                #
                # The twelve-line warning that used to cover this fired on every
                # rebuild of a machine that was already logging into Omarchy correctly.
                # This is the same fact in one line, printed only when the situation
                # applies: home-manager owns the hypr config, so Omarchy's own is not
                # installed and the session entry is the way in.
                if [ -e "${config.xdg.configHome}/hypr/hyprland.lua" ] \
                  && [ -L "${config.xdg.configHome}/hypr/hyprland.lua" ]; then
                  echo "nixarchy: ~/.config/hypr is yours; log in through the \"Omarchy\" session for Omarchy's desktop"
                fi

                # install/user/theme.sh. btop.conf asks for a theme named "current",
                # and omarchy-theme-set-templates renders btop.theme into the current
                # theme on every switch, so this one symlink is what makes btop follow
                # the theme. Dangling until the first theme is set, which is fine.
                run mkdir -p "${config.xdg.configHome}/btop/themes"
                run ln -snf \
                  "${config.home.homeDirectory}/.local/state/omarchy/current/theme/btop.theme" \
                  "${config.xdg.configHome}/btop/themes/current.theme"

                run mkdir -p "${config.home.homeDirectory}/.local/state/omarchy/current"

                # Why: docs/internals/modules/home.md#the-hyprland-toggles-tree-and-deliberately-only-fl
                seed_file "${omarchyPath}/default/hypr/toggles/flags.lua" \
                  "${config.home.homeDirectory}/.local/state/omarchy/toggles/hypr/flags.lua"

                # tensaku's shipped default. Nothing reads it yet -- tensaku-edit, the
                # screenshot editor omarchy-capture-screenshot reaches for, is not
                # packaged here -- but it is one of the files upstream's /etc/skel
                # plants, and seeding it now means packaging tensaku later does not need
                # a second pass over $HOME.
                seed_dir "${omarchyPath}/default/tensaku" \
                  "${config.home.homeDirectory}/.local/state/tensaku"

                # omarchy-branding-screensaver writes straight into this directory and
                # never creates it, so editing the screensaver text failed with
                # "E212: Can't open file for writing". Upstream's config skeleton does
                # not ship it either.
                run mkdir -p "${config.xdg.configHome}/omarchy/branding"

                # Why: docs/internals/modules/home.md#and-the-two-files-that-belong-in-it-which-upstream
                seed_file "${omarchyPath}/icon.txt" \
                  "${config.xdg.configHome}/omarchy/branding/about.txt"
                seed_file "${omarchyPath}/logo.txt" \
                  "${config.xdg.configHome}/omarchy/branding/screensaver.txt"

                # #942. Dictation's config, seeded rather than managed, for the
                # reason this whole block exists: `voxtype configure` and
                # `voxtype config set` both write this file, and the bar's
                # Dictation indicator runs the first of them on click. Home
                # Manager's services.voxtype would write it as a read-only
                # store symlink through xdg.configFile, so `settings` is left
                # unset there and this supplies upstream's default instead.
                #
                # Unconditional, like every other seed here: a config file for
                # a daemon that is not running costs nothing, and gating it on
                # the option would mean a machine that enables dictation later
                # never gets one.
                seed_file "${omarchyPath}/default/voxtype/config.toml" \
                  "${config.xdg.configHome}/voxtype/config.toml"

                # Why: docs/internals/modules/home.md#the-extensions-directory-and-one-thing-to-undo-in-
                run mkdir -p "${config.xdg.configHome}/omarchy/extensions"
                case "$(readlink "${menuExtensionPath}" 2>/dev/null)" in
                  /etc/nixarchy/*)
                    run rm -f "${menuExtensionPath}"
                    echo "nixarchy: ${menuExtensionPath} is yours now, not a link into /etc"
                    ;;
                esac
                seed_file "${omarchyPath}/config/omarchy/extensions/omarchy-menu.jsonc" \
                  "${menuExtensionPath}"

                # Why: docs/internals/modules/home.md#agent-skills-relinked-on-every-activation
                #
                # A command, not a loop here: an activation block is reachable
                # only by activating, so nothing could check the one thing that
                # decides whether every agent on this machine sees its skills
                # (#888). checks.skills-relink drives the package instead.
                run ${pkgs.callPackage ../pkgs/skills-relink.nix { }}/bin/nixarchy-skills-relink \
                  "${config.home.homeDirectory}" \
                  --own "${omarchyPath}/default/agents/skills"${lib.optionalString nixSkills " \\\n                  --guarded \"${nixSkillsTree}/share/nix-skills\""}

                # Why: docs/internals/modules/home.md#declared-plugins-linked-in-by-the-id-their-manifes
                run mkdir -p "${config.xdg.configHome}/omarchy/plugins"
                ${
                  let
                    dir = "${config.xdg.configHome}/omarchy/plugins";
                    manifest = "${dir}/.nixarchy-managed";
                    # Built OUTSIDE the watched directory: the shell reloads every
                    # plugin on any event in `dir`, and a temp file there is an event
                    # even though its name is hidden (#710).
                    staging = "${config.xdg.configHome}/omarchy/.nixarchy-managed.new";
                  in
                  ''
                    # Reconcile, never relink: the shell reloads every plugin on any
                    # change in this directory, so a link whose target is already right
                    # is left alone (#710). Only a missing or changed link is written.
                    # A dry run computes the same reconcile into a throwaway file and writes
                    # nothing of ours (#1276).
                    nixarchy_staging="${staging}"
                    if [[ -v DRY_RUN ]]; then nixarchy_staging=$(${pkgs.coreutils}/bin/mktemp); fi
                    run rm -f "$nixarchy_staging"
                    : > "$nixarchy_staging"
                    ${lib.concatMapStringsSep "
        " (drv: ''
                      id=$(cat ${drv}/id)
                      target=$(readlink -f ${drv}/plugin)
                      if [ -e "${dir}/$id" ] && [ ! -L "${dir}/$id" ]; then
                        echo "nixarchy: ${dir}/$id is your own directory, not replacing it"
                        # Recorded as DECLARED-but-not-linked (#959). Without this
                        # line nothing downstream can tell "we never shipped that"
                        # from "we shipped it and something is standing in front of
                        # it" -- which is how a hand-cloned plugin held its commit
                        # through a pin bump on razer, with a green deploy.
                        #
                        # The marker goes in the same file rather than a second one
                        # so the removal loop below is untouched: it greps exact
                        # lines, so "!id" never matches a bare "id" and a shadowed
                        # plugin is never removed -- already what this branch wants.
                        ourver=$(cat ${drv}/version 2>/dev/null || echo "?")
                        printf '!%s\t%s\n' "$id" "$ourver" >> "$nixarchy_staging"
                      else
                        if [ "$(readlink "${dir}/$id")" != "$target" ]; then
                          run ln -sfn "$target" "${dir}/$id"
                        fi
                        echo "$id" >> "$nixarchy_staging"
                      fi
                    '') (lib.attrValues validatedPlugins)}
                    # A plugin dropped from the configuration goes away. Guarded on
                    # being a symlink: if you replaced one with a real checkout, that
                    # is yours and is left alone.
                    if [ -e "${manifest}" ]; then
                      while IFS= read -r stale; do
                        [ -n "$stale" ] || continue
                        if ! grep -qxF "$stale" "$nixarchy_staging" && [ -L "${dir}/$stale" ]; then
                          run rm -f "${dir}/$stale"
                        fi
                      done < "${manifest}"
                    fi
                    # The manifest exists only while this module DECLARED something.
                    # It used to say "planted", and that stopped being true with
                    # #959: a machine where every declared plugin is shadowed by a
                    # real directory now writes a manifest of nothing but "!" lines,
                    # having planted none of them. That is the point -- it is the
                    # only record that we meant to.
                    #
                    # An empty file in a user's plugins directory still means nothing
                    # to them, so nothing declared is still no manifest. Hidden names
                    # are ignored by the shell's watcher.
                    if [ ! -s "$nixarchy_staging" ]; then
                      run rm -f "${manifest}" "$nixarchy_staging"
                    elif cmp -s "$nixarchy_staging" "${manifest}"; then
                      rm -f "$nixarchy_staging"
                    else
                      run mv "$nixarchy_staging" "${manifest}"
                    fi
                    if [[ -v DRY_RUN ]]; then rm -f "$nixarchy_staging"; fi
                  ''
                }

                # The app selection. Seeded once and never touched again -- it holds
                # the user's picks, and clobbering it would silently undo them.
                # /etc/nixarchy/apps-template.nix always holds the current full list,
                # so a newly packaged app is discoverable with a diff against it.
                # Three files, plus home.nix when Home Manager uses global pkgs.
                # Each seeded independently and only when absent, so a machine
                # that predates the split gains the missing ones and keeps the
                # apps.nix it already has.
                run mkdir -p "${config.xdg.configHome}/nixarchy"
                for part in apps services advanced${
                  lib.optionalString (osConfig.home-manager.useGlobalPkgs or false) " home"
                }; do
                  if [ ! -e "${config.xdg.configHome}/nixarchy/$part.nix" ] \
                    && [ -e "/etc/nixarchy/$part-template.nix" ]; then
                    run ${pkgs.coreutils}/bin/install -m600 \
                      "/etc/nixarchy/$part-template.nix" \
                      "${config.xdg.configHome}/nixarchy/$part.nix"
                  fi
                done

                # First-run theme. omarchy-theme-set is the only thing that may write
                # this tree; running it headless avoids poking a shell that is not up.
                theme_name="${config.home.homeDirectory}/.local/state/omarchy/current/theme.name"
                # Before the vanished-theme check: Retro 82 became Afterglow, and the person's
                # folders move with it (#2281). Upstream's login migration would be too late.
                run env OMARCHY_PATH="${omarchyPath}" OMARCHY_THEME_HEADLESS=1 \
                  PATH="${cfg.package}/bin:${lib.makeBinPath cfg.package.passthru.runtimeDeps}:$PATH" \
                  ${pkgs.runtimeShell} "${omarchyPath}/lib/nixarchy-retro-82.sh" ||
                  echo "nixarchy: could not move the Retro 82 theme to Afterglow; choose it from Appearance > Theme"
                default_theme="${cfg.defaultTheme}"
                if [ "$default_theme" = retro-82 ] && [ -d "${omarchyPath}/themes/afterglow" ] &&
                  [ ! -d "${omarchyPath}/themes/retro-82" ] &&
                  [ ! -d "${config.xdg.configHome}/omarchy/themes/retro-82" ]; then
                  default_theme=afterglow
                fi
                name=
                if [ -f "$theme_name" ]; then
                  name=$(<"$theme_name")
                  name=''${name//[[:space:]]/}
                fi
                target=
                if [ -z "$name" ]; then
                  target="$default_theme"
                elif [ ! -d "${omarchyPath}/themes/$name" ] &&
                  [ ! -d "${config.xdg.configHome}/omarchy/themes/$name" ]; then
                  target="$default_theme"
                  if [ ! -d "${omarchyPath}/themes/$target" ] &&
                    [ ! -d "${config.xdg.configHome}/omarchy/themes/$target" ]; then
                    target=tokyo-night
                  fi
                fi
                if [ -n "$target" ]; then
                  # PATH, not just the absolute path to the script: omarchy-theme-set
                  # calls its siblings by bare name -- omarchy-theme-set-templates and
                  # omarchy-theme-color among them -- and has no `set -e`. Without the
                  # package on PATH they were simply not found and it carried on and
                  # exited 0, so no template was ever rendered: the first-run theme had
                  # no btop.theme, foot.ini, alacritty.toml or gum_env.lua at all.
                  if run env OMARCHY_PATH="${omarchyPath}" OMARCHY_THEME_HEADLESS=1 \
                    PATH="${cfg.package}/bin:${lib.makeBinPath cfg.package.passthru.runtimeDeps}:$PATH" \
                    ${cfg.package}/bin/omarchy-theme-set "$target" &&
                    [ -f "$theme_name" ] && [ "$(<"$theme_name")" = "$target" ] &&
                    [ -e "${config.home.homeDirectory}/.local/state/omarchy/current/theme/colors.toml" ]; then
                    if [ -n "$name" ]; then
                      echo "nixarchy: theme '$name' no longer exists; applied '$target' (#1705)"
                      marker_dir="${config.home.homeDirectory}/.local/state/nixarchy"
                      marker="$marker_dir/theme-fallback"
                      tmp="$marker.tmp.$$"
                      if run mkdir -p "$marker_dir" &&
                        { printf '%s\n%s\n' "$name" "$target" | run tee "$tmp" >/dev/null; } &&
                        run mv "$tmp" "$marker"; then :; fi
                    fi
                  # A dry run only echoes the call, so its checks cannot pass: say nothing.
                  elif [ -n "$name" ] && [ -z "''${DRY_RUN:-}" ]; then
                    echo "nixarchy: could not apply '$target' in place of vanished theme '$name'; trying again at the next switch" >&2
                  fi
                fi
        ${nvimActivation}
      '';
    };

    # Why: docs/internals/modules/home.md#the-first-run-theme-above-is-applied-headless-whic
    systemd.user.services = {
      # The unit exists only after the consent script enables the app (#1613).
      superwhisper = lib.mkIf (appEnabled "superwhisper") {
        Unit = {
          Description = "Superwhisper dictation";
          After = [ "graphical-session.target" ];
          PartOf = [ "graphical-session.target" ];
        };
        Service.ExecStart = "${osConfig.programs.nixarchy.apps.superwhisper.package}/bin/superwhisper daemon";
        Install.WantedBy = [ "graphical-session.target" ];
      };

      omarchy-theme-gnome = {
        Unit = {
          Description = "Apply the current Omarchy theme's light/dark mode to GTK";
          After = [ "graphical-session.target" ];
          PartOf = [ "graphical-session.target" ];
        };
        Service = {
          Type = "oneshot";
          # omarchy-theme-set-gnome shells out to omarchy-theme-color and
          # gsettings, and a user unit does not inherit the login PATH.
          Environment = [
            "PATH=${cfg.package}/bin:${pkgs.glib}/bin:${pkgs.coreutils}/bin:/run/current-system/sw/bin:%h/.nix-profile/bin"
            "OMARCHY_PATH=${omarchyPath}"
          ];
          ExecStart = [
            "${cfg.package}/bin/omarchy-theme-set-gnome"
            "${cfg.package}/bin/omarchy-cursor-set"
          ];
          ExecStartPost = lib.optional themeEngineGtk "-${osConfig.programs.nixarchyThemeEngine.package}/bin/hyprchroma --target=gtk --force --quiet";
        };
        Install.WantedBy = [ "graphical-session.target" ];
      };

      # Follows NetworkManager so a Wi-Fi network linked to Home or Work sets the
      # weather place (#152). Exits 0 at once on a machine with no Wi-Fi device.
      # The store path, not PATH: a user unit does not inherit the login PATH.
      nixarchy-location-watch = {
        Unit = {
          Description = "Set the location from the Wi-Fi network (nixarchy-location)";
          # A machine without NetworkManager fails each start; give up after five.
          StartLimitIntervalSec = 600;
          StartLimitBurst = 5;
          After = [ "graphical-session.target" ];
          PartOf = [ "graphical-session.target" ];
        };
        Service = {
          ExecStart = "${nixarchyPkgs.nixarchy-location}/bin/nixarchy-location watch";
          Restart = "on-failure";
          RestartSec = 30;
        };
        Install.WantedBy = [ "graphical-session.target" ];
      };

      # #1153, backported onto v4.0.4 from omacom/omarchy #6792 and #12429.
      # Modelled on omarchy-theme-gnome just above: a user unit, because owed
      # draws through the graphical session rather than needing one of its own.
      owed = lib.mkIf oweOn {
        Unit = {
          Description = "owe video and GIF desktop backgrounds and lock-screen feed";
          PartOf = [ "graphical-session.target" ];
          After = [ "graphical-session.target" ];
        };
        Service = {
          # As upstream's systemd/owed.service: --prepare-intro decodes the
          # login intro offscreen and leaves the still with the shell until
          # the shell asks, so the clip is not spent while owed waits on a
          # starting shell (olafkfreund/nixos_config#3147). An empty
          # resolve (intros or animations off) keeps ordinary startup.
          ExecStart = "${pkgs.bash}/bin/bash -c 'exec ${owe}/bin/owed --prepare-intro \"$(${omarchyPath}/bin/omarchy-theme-bg-boot-intro --resolve-startup 2>/dev/null)\"'";
          # Only owed gets the stop signal, so it can hand the background
          # back to the shell before it stops the renderer itself.
          KillMode = "mixed";
          Restart = "on-failure";
          RestartSec = 2;
          Environment = [
            # omarchy-shell finds the running shell through `qs`, which only the
            # package's runtimeDeps carry; without it every handoff reads
            # "omarchy-shell is not running" (#1153, found by checks.session).
            "PATH=${lib.makeBinPath ([ cfg.package ] ++ cfg.package.passthru.runtimeDeps)}"
            "OMARCHY_PATH=${omarchyPath}"
          ];
        };
        Install.WantedBy = [ "graphical-session.target" ];
      };
    };

    # Omarchy's own extension point -- omarchy-theme-set ends with
    # `omarchy-hook theme-set`, which runs everything in this directory. Going
    # through it rather than replacing omarchy-theme-set-gnome means the cursor
    # follows a theme change without this repo owning a fork of that script.
    xdg.configFile = {
      "nixarchy/version" = lib.mkIf (osConfig == null) {
        text = lib.mkDefault (
          let
            r = import ./revision.nix inputs.self;
          in
          "${r.shortRev} ${r.date}\n"
        );
      };
      "omarchy/hooks/theme-set.d/cursor" = {
        executable = true;
        text = ''
          #!/usr/bin/env bash
          exec ${cfg.package}/bin/omarchy-cursor-set
        '';
      };

      # The SDDM greeter follows the theme (nixarchy-greeter-sync exits 0 when
      # programs.nixarchy.greeterThemeUser is off).
      "omarchy/hooks/theme-set.d/20-greeter" = {
        executable = true;
        text = ''
          #!/usr/bin/env bash
          exec ${greeterSync}/bin/nixarchy-greeter-sync
        '';
      };
      "omarchy/hooks/post-boot.d/20-greeter" = {
        executable = true;
        text = ''
          #!/usr/bin/env bash
          exec ${greeterSync}/bin/nixarchy-greeter-sync
        '';
      };

      # Same extension point as the cursor hook above, so a theme switch pokes
      # owed to resync without this repo owning a copy of omarchy-theme-set.
      "omarchy/hooks/theme-set.d/10-owe-sync" = lib.mkIf oweOn {
        executable = true;
        text = ''
          #!/usr/bin/env bash
          exec ${owe}/share/owe/10-owe-sync "$@"
        '';
      };
    };

    # The default agent, recorded where omarchy-agent and the menu read it.
    #
    # ~/.config/omarchy/defaults/agent is upstream's file, written by
    # omarchy-default-agent when someone picks an agent from the menu. That
    # makes the choice imperative: it does not survive a reinstall and does not
    # travel to the next machine, which is the one thing this project exists to
    # replace.
    #
    # Written on every activation rather than seeded once, and the difference
    # matters: the option is the configuration's answer to "which agent", and a
    # menu click that outlived a rebuild would be a second answer with no
    # record. The menu still works -- it writes this file and takes effect
    # immediately -- it just does not outlive the next rebuild on a machine
    # that has declared one. programs.nixarchy.defaultAgent says so.
    #
    # Not an xdg.configFile, for the same reason the opencode provider below is
    # not: a read-only symlink here would make omarchy-default-agent fail at
    # the moment someone clicks the menu, which is worse than being overwritten
    # later.
    home.activation.nixarchyDefaultAgent = lib.mkIf (defaultAgent != null) (
      lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        agentfile="''${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/defaults/agent"
        run mkdir -p "$(dirname "$agentfile")"

        # Temp file and move, so an interrupted activation cannot leave the
        # menu reading half an agent name and launching nothing. Beside the
        # file so the move is a rename, and not at all on a dry run (#1276).
        if [[ -v DRY_RUN ]]; then
          echo "nixarchy: would set the default agent to "${lib.escapeShellArg selectedDefaultAgent}
        else
          tmp=$(${pkgs.coreutils}/bin/mktemp "$agentfile.XXXXXX")
          printf '%s\n' ${lib.escapeShellArg selectedDefaultAgent} > "$tmp"
          [ ! -e "$agentfile" ] || ${pkgs.coreutils}/bin/chmod --reference="$agentfile" "$tmp"
          ${pkgs.coreutils}/bin/mv "$tmp" "$agentfile"
        fi
      ''
    );

    home.activation.nixarchyDictationSelection =
      lib.mkIf (!(osConfig.programs.nixarchy.allowUnfree or true))
        (
          # After the seed, which copies upstream's default (`superwhisper`) into a new home.
          lib.hm.dag.entryAfter [ "writeBoundary" "nixarchySeed" ] ''
            selection="${config.xdg.configHome}/omarchy/defaults/dictation"
            if [ -f "$selection" ] && [ ! -L "$selection" ] && [ "$(cat "$selection")" = superwhisper ] &&
              ! command -v superwhisper >/dev/null 2>&1; then
              if [[ -v DRY_RUN ]]; then
                echo "nixarchy: would switch missing Superwhisper selection to Voxtype"
              else
                printf '%s\n' voxtype > "$selection"
              fi
            fi
          ''
        );

    # #2182: Superwhisper off on a nixarchy machine. Why: docs/internals/modules/lessons.md#superwhisper-off
    # Before writeBoundary, like #2180's repair: ahead of any reload this switch causes.
    home.activation.nixarchySuperwhisperRetire = lib.mkIf superwhisperOff (
      lib.hm.dag.entryBefore [ "writeBoundary" ] ''
        run env PATH=${
          lib.makeBinPath [
            pkgs.coreutils
            pkgs.procps
            pkgs.gawk
          ]
        }:$PATH ${pkgs.bash}/bin/bash ${./retire-dictation-bridge.sh} "${config.xdg.configHome}" "${lib.concatStringsSep ":" config.home.sessionPath}"
      ''
    );

    # #2179: shortcuts.lua names run.sh by store path, so it would keep starting the
    # unpatched bridge; point it at this package's. A bridge started before the fix is
    # Hyprland's own popen child, and the reload this switch causes would wait on it
    # forever: end it (Hyprland ignores SIGPIPE). Detached bridges have another parent.
    home.activation.nixarchySuperwhisperBridge = lib.mkIf (appEnabled "superwhisper") (
      lib.hm.dag.entryBefore [ "writeBoundary" ] ''
        lua="${config.xdg.configHome}/superwhisper/shortcuts.lua"
        app="${osConfig.programs.nixarchy.apps.superwhisper.package}/share/superwhisper/app"
        if [ -f "$lua" ] && [ ! -L "$lua" ] && ! ${pkgs.gnugrep}/bin/grep -qF "$app/run.sh" "$lua"; then
          run ${pkgs.gnused}/bin/sed -i -E \
            "s#/nix/store/[a-z0-9]{32}-superwhisper-[^/']*/share/superwhisper/app/run\.sh#$app/run.sh#g" "$lua"
        fi
        for pid in $(${pkgs.procps}/bin/pgrep -f shortcut-bridge || true); do
          mapfile -d "" -t argv < "/proc/$pid/cmdline" 2>/dev/null || continue
          case "''${argv[0]:-} ''${argv[1]:-}" in
            */share/superwhisper/app/bin/superwhisper" shortcut-bridge") ;;
            *) continue ;;
          esac
          parent=$(${pkgs.gawk}/bin/awk '{ print $4 }' "/proc/$pid/stat" 2>/dev/null) || continue
          case "$(readlink "/proc/$parent/exe" 2>/dev/null)" in
            *[Hh]yprland*) run kill -KILL "$pid" || true ;;
          esac
        done
      ''
    );

    # #1625: removes upstream's exact generated mise launchers, which can only fail now,
    # and records what mise left. Nothing else is deleted.
    home.activation.nixarchyMiseUnshadow = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run env PATH=${
        lib.makeBinPath [
          pkgs.coreutils
          pkgs.diffutils
          pkgs.gnugrep
        ]
      }:$PATH ${omarchyPath}/bin/omarchy-mise-unshadow ||
        echo "nixarchy: omarchy-mise-unshadow failed; mise launchers not checked" >&2
    '';

    # #1491: register the copy-url and yt-dlp native hosts. The scripts write
    # ~/.config/<browser>/NativeMessagingHosts/*.json pointing at the
    # /run/current-system/sw/bin host (patched in the omarchy package); standalone
    # Home Manager has no such path, so it skips.
    home.activation.nixarchyChromiumHosts = lib.hm.dag.entryAfter [ "nixarchySeed" ] ''
      if [ -x /run/current-system/sw/bin/omarchy-chromium-copy-url-host ]; then
        for s in copy-url ytdlp; do
          run env PATH=${
            lib.makeBinPath [
              pkgs.coreutils
              pkgs.gnused
            ]
          }:$PATH OMARCHY_PATH=${omarchyPath} ${omarchyPath}/bin/omarchy-install-chromium-$s ||
            echo "nixarchy: omarchy-install-chromium-$s failed; the browser extension host is not registered" >&2
        done
      fi
    '';

    # #1803: installing T3 Code skips Arch's theming steps; publish its palette and select it once without replacing a choice.
    home.activation.nixarchyT3CodeTheme = lib.mkIf (appEnabled "t3-code") (
      lib.hm.dag.entryAfter [ "nixarchySeed" ] ''
        # A T3CODE_HOME set only in a shell rc file does not reach activation.
        ${
          if config.home.sessionVariables ? T3CODE_HOME then
            "t3home=${lib.escapeShellArg config.home.sessionVariables.T3CODE_HOME}"
          else
            ''t3home="$HOME/.t3"''
        }
        marker=${lib.escapeShellArg "${config.xdg.stateHome}/nixarchy/t3code-theme-selected"}
        t3="${osConfig.programs.nixarchy.apps.t3-code.package}/bin/t3"
        warn() { echo "nixarchy: T3 Code: $*" >&2; }
        # Quattro publishes through jq and adds its chrome as `css`, so compare content, not bytes.
        samePalette() {
          local a b
          a=$(${pkgs.jq}/bin/jq -S 'del(.css)' "$1") && b=$(${pkgs.jq}/bin/jq -S 'del(.css)' "$2") && [ "$a" = "$b" ]
        }

        if ! run mkdir -p "$t3home/userdata" ${lib.escapeShellArg "${config.xdg.stateHome}/nixarchy"}; then
          warn "could not create profile or state directory"
        else
          if run env PATH=${
            lib.makeBinPath [
              pkgs.coreutils
              pkgs.gnused
              pkgs.gnugrep
              pkgs.util-linux
              pkgs.jq
            ]
          }:$PATH OMARCHY_PATH=${omarchyPath} T3CODE_HOME="$t3home" ${omarchyPath}/bin/omarchy-theme-set-t3code; then
            if [ -f "$HOME/.local/state/omarchy/current/theme/t3code.json" ] &&
              samePalette "$HOME/.local/state/omarchy/current/theme/t3code.json" "$t3home/userdata/themes/omarchy.json" &&
              [ ! -e "$marker" ]; then
              settings="$t3home/userdata/settings.json"
              if [ ! -e "$settings" ]; then
                rc=1
              else
                rc=0
                ${pkgs.jq}/bin/jq -e 'has("defaultTheme")' "$settings" >/dev/null || rc=$?
              fi
              case "$rc" in
                1)
                  if run ${pkgs.coreutils}/bin/timeout -k 5 20 "$t3" theme set omarchy --base-dir "$t3home"; then
                    run touch "$marker" || warn "could not record theme selection"
                  else
                    warn "could not select the Omarchy theme"
                  fi
                  ;;
                0) run touch "$marker" || warn "could not record existing theme choice" ;;
                *) warn "could not read $settings (jq exit $rc)" ;;
              esac
            fi
          else
            warn "could not publish the Omarchy palette"
          fi
        fi
      ''
    );

    # #942: clear the hand-written voxtype unit before Home Manager trips over
    # it. Measured on razer, which is the state of anyone who followed
    # Omarchy's own install instructions:
    #
    #   -rw-r--r-- ~/.config/systemd/user/voxtype.service   (a REAL file)
    #   ExecStart=/nix/store/...-voxtype-1.0.1/bin/.voxtype-wrapped daemon
    #
    # `voxtype setup systemd` writes that, and Home Manager writes its own
    # units into the same directory. `checkLinkTargets` refuses to replace a
    # real file it does not own, so without this, turning dictation on does not
    # fix dictation -- it makes `home-manager-<user>.service` FAIL, for exactly
    # the people the fix is for. modules/AGENTS.md records the same collision
    # from nixi 0.9 -> 0.10 and says any module making the same move needs the
    # same step.
    #
    # entryBefore checkLinkTargets, because that is the check being tripped;
    # every other activation here is entryAfter writeBoundary, which is far too
    # late.
    #
    # Narrow on purpose, three ways. It runs only when dictation is being
    # turned ON -- a machine that leaves it off keeps whatever unit its owner
    # wrote, because we are not taking the name over. It removes only a real
    # FILE, never a symlink, which is what Home Manager's own would be. And it
    # matches on `.voxtype-wrapped`, the signature of `voxtype setup systemd`:
    # a unit somebody wrote by hand for their own reasons does not contain a
    # wrapped store path and is left alone.
    home.activation.nixarchyVoxtypeUnitMigration =
      lib.mkIf ((options.services ? voxtype) && (osConfig.programs.nixarchy.dictation.enable or false))
        (
          lib.hm.dag.entryBefore [ "checkLinkTargets" ] ''
            voxUnit="${config.xdg.configHome}/systemd/user/voxtype.service"
            if [ -f "$voxUnit" ] && [ ! -L "$voxUnit" ] &&
               ${pkgs.gnugrep}/bin/grep -q '\.voxtype-wrapped' "$voxUnit"; then
              echo "nixarchy: removing the hand-written voxtype.service" \
                "(ExecStart pointed at .voxtype-wrapped, which breaks on the" \
                "next upgrade); nixarchy manages this unit now" >&2
              run rm -f "$voxUnit"
              # The enable symlinks too, or systemd is left pointing at a unit
              # that no longer exists and reports it on every daemon-reload.
              for w in "${config.xdg.configHome}"/systemd/user/*.wants/voxtype.service; do
                [ -L "$w" ] || continue
                run rm -f "$w"
              done
            fi
          ''
        );

    # ---- #623: the NixOS MCP server, in the agents that have one --------
    #
    # Three agents everywhere, and a fourth -- pi -- where it is installed.
    # `~/.agents` has no documented MCP configuration file, and a path invented
    # for it would be a feature that writes a file nothing reads -- the shape
    # §2 of AGENTS.md is about. Named here so the gap is a decision rather than
    # an oversight; close it the day that convention documents one. Pi was the
    # other half of this gap until 0.99.2, whose `pi mcp --help` documents
    # `~/.pi/agent/mcp.json`: that is the condition this comment set, so pi's
    # writers below exist. They are gated on `piMcp`, not `piOn`: pi being
    # installed is necessary but not sufficient, because `mcp` is on for
    # everyone and `mergeJson` creates the file it merges into, and
    # nixarchy's own pi pin is older than 0.99.2 and does not read it.
    home.activation.nixarchyMcpClaude = lib.mkIf mcpEnabled (mergeJson {
      what = "the NixOS MCP server";
      # Claude Code's user scope is ~/.claude.json, not a file under
      # ~/.claude/ -- the directory beside it is where the skills go. It is a
      # large stateful file the tool rewrites constantly, which is exactly why
      # this merges into it rather than generating it.
      file = "${config.home.homeDirectory}/.claude.json";
      json = mcpConfig {
        flavor = "claude-code";
        fileName = "nixarchy-mcp-claude.json";
      };
    });

    home.activation.nixarchyMcpOpencode = lib.mkIf mcpEnabled (mergeJson {
      what = "the NixOS MCP server";
      # The same file nixarchyOpencodeProvider below writes the local model
      # into, and merged the same way, so the two cannot undo each other.
      file = "${config.xdg.configHome}/opencode/opencode.json";
      json = mcpConfig {
        flavor = "opencode";
        fileName = "nixarchy-mcp-opencode.json";
      };
    });

    home.activation.nixarchyMcpCodex = lib.mkIf mcpEnabled (appendToml {
      what = "The NixOS MCP server";
      file = "${config.home.homeDirectory}/.codex/config.toml";
      table = "mcp_servers.nixos";
      toml = mcpConfig {
        flavor = "codex";
        format = "toml";
        fileName = "nixarchy-mcp-codex.toml";
      };
      programs = [
        "mcp-nixarchy"
        "mcp-nixos" # its old name
      ];
    });
    home.activation.nixarchyMcpPi = lib.mkIf (mcpEnabled && piMcp) (mergeJson {
      what = "the NixOS MCP server";
      file = "$HOME/.pi/agent/mcp.json";
      json = mcpConfig {
        flavor = "claude-code";
        fileName = "nixarchy-mcp-pi.json";
      };
    });

    home.activation.nixarchyVmMcpClaude = vmWriter "claude";
    home.activation.nixarchyVmMcpCodex = vmWriter "codex";
    home.activation.nixarchyVmMcpOpencode = vmWriter "opencode";
    home.activation.nixarchyVmMcpPi = vmWriter "pi";

    # ---- #773: ai-mirror's MCP server, only when asked for -------------------
    #
    # The same agents and the same helpers as the NixOS server above,
    # under its own switch. Both helpers only ever add, so the off state is
    # not "write nothing": it is the removal below, which takes back an entry
    # whose command is our store path and leaves one the user wrote.
    home.activation.nixarchyAiMirrorMcpClaude = lib.mkIf aiMirrorMcp (mergeJson {
      what = "ai-mirror's MCP server";
      file = "${config.home.homeDirectory}/.claude.json";
      json = aiMirrorConfig {
        flavor = "claude-code";
        fileName = "nixarchy-ai-mirror-mcp-claude.json";
      };
    });
    home.activation.nixarchyAiMirrorMcpOpencode = lib.mkIf aiMirrorMcp (mergeJson {
      what = "ai-mirror's MCP server";
      file = "${config.xdg.configHome}/opencode/opencode.json";
      json = aiMirrorConfig {
        flavor = "opencode";
        fileName = "nixarchy-ai-mirror-mcp-opencode.json";
      };
    });
    home.activation.nixarchyAiMirrorMcpCodex = lib.mkIf aiMirrorMcp (appendToml {
      what = "ai-mirror's MCP server";
      file = "${config.home.homeDirectory}/.codex/config.toml";
      table = "mcp_servers.ai-mirror";
      toml = aiMirrorConfig {
        flavor = "codex";
        format = "toml";
        fileName = "nixarchy-ai-mirror-mcp-codex.toml";
      };
      programs = [ "ai-mirror" ];
    });
    home.activation.nixarchyAiMirrorMcpPi = lib.mkIf (aiMirrorMcp && piMcp) (mergeJson {
      what = "ai-mirror's MCP server";
      file = "$HOME/.pi/agent/mcp.json";
      json = aiMirrorConfig {
        flavor = "claude-code";
        fileName = "nixarchy-ai-mirror-mcp-pi.json";
      };
    });
    home.activation.nixarchyAiMirrorMcpRemove = lib.mkIf (!aiMirrorMcp) (
      lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        run ${pkgs.callPackage ../pkgs/ai-mirror-mcp-remove.nix { }}/bin/nixarchy-ai-mirror-mcp-remove \
          "${config.home.homeDirectory}/.claude.json" \
          "${config.xdg.configHome}/opencode/opencode.json" \
          "${config.home.homeDirectory}/.codex/config.toml" \
          "$HOME/.pi/agent/mcp.json"
      ''
    );

    # The switch is still on, but pi has gone -- or pi is installed but too
    # old to read the file, which is the same "no writer, stale entry" case:
    # dropping pi from programs.nixarchy.localAi.agents, or never reaching
    # piMcp, gates its writer off, and the removal above only runs when the
    # SWITCH goes off -- so without this the entry nixarchy wrote stays in
    # ~/.pi/agent/mcp.json, naming a store path that will be collected. Only
    # pi's file is passed; the other three agents are still connected and
    # must keep their entries.
    home.activation.nixarchyAiMirrorMcpPiRemove = lib.mkIf (aiMirrorMcp && !piMcp) (
      lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        run ${pkgs.callPackage ../pkgs/ai-mirror-mcp-remove.nix { }}/bin/nixarchy-ai-mirror-mcp-remove \
          "" "" "" "$HOME/.pi/agent/mcp.json"
      ''
    );

    # ---- #630: nixd, in the editors the Install menu offers --------------
    #
    # Every block is gated on the editor actually being selected. nixd itself
    # is on PATH from modules/nixos.nix; what these do is the half a user
    # cannot be expected to write, which is telling it which flake and which
    # attribute -- see programs.nixarchy.nixdSettings.
    home.activation.nixarchyNixdZed = lib.mkIf (languageServer && appEnabled "zed") (mergeJson {
      what = "nixd";
      file = "${config.xdg.configHome}/zed/settings.json";
      json = pkgs.writeText "nixarchy-zed-nixd.json" (
        builtins.toJSON {
          lsp.nixd.initialization_options = nixdSettings;
          # Zed ships nil as its Nix default, and a language_servers list
          # naming only nixd would still leave nil running -- the `!` prefix
          # is Zed's own way of removing a default, and without it two servers
          # answer every completion request.
          languages.Nix.language_servers = [
            "nixd"
            "!nil"
          ];
        }
      );
    });

    # VSCode and Cursor read the same settings file under different product
    # directories, and both go through the Nix IDE extension -- `nix.*` are
    # its settings, not the editor's. `nix.serverPath` is an absolute store
    # path on purpose: the extension spawns the server itself, and it does not
    # inherit the login shell's PATH when the editor was launched from a
    # desktop file.
    home.activation.nixarchyNixdVscode = lib.mkIf (languageServer && appEnabled "vscode") (mergeJson {
      what = "nixd";
      file = "${config.xdg.configHome}/Code/User/settings.json";
      json = vscodeNixdSettings;
    });

    home.activation.nixarchyNixdCursor = lib.mkIf (languageServer && appEnabled "cursor") (mergeJson {
      what = "nixd";
      file = "${config.xdg.configHome}/Cursor/User/settings.json";
      json = vscodeNixdSettings;
    });

    # #2368: the catalogue's editors only; a Home Manager programs.vscode
    # sets programs.vscode.argvSettings itself (Mode A).
    home.activation.nixarchyKeyringVscode = lib.mkIf (keyringOn && appEnabled "vscode") (argvKeyring {
      what = "VS Code";
      file = "${config.home.homeDirectory}/.vscode/argv.json";
    });

    home.activation.nixarchyKeyringCursor = lib.mkIf (keyringOn && appEnabled "cursor") (argvKeyring {
      what = "Cursor";
      file = "${config.home.homeDirectory}/.cursor/argv.json";
    });

    # Helix takes its language server configuration as TOML, and what it puts
    # under `[language-server.nixd.config]` is what it sends as the LSP
    # initializationOptions -- the same attrset the other three editors get,
    # spelled in Helix's file.
    home.activation.nixarchyNixdHelix = lib.mkIf (languageServer && appEnabled "helix") (appendToml {
      what = "nixd, the Nix language server";
      file = "${config.xdg.configHome}/helix/languages.toml";
      table = "language-server.nixd";
      toml = (pkgs.formats.toml { }).generate "nixarchy-helix-nixd.toml" {
        language-server.nixd = {
          command = "nixd";
          config = nixdSettings;
        };
        # A [[language]] entry rather than a table: this is how Helix takes a
        # per-language override, and without it the `nixd` server defined
        # above is configured and never used.
        language = [
          {
            name = "nix";
            language-servers = [ "nixd" ];
          }
        ];
      };
    });

    # Neovim, through the LazyVim tree this module already seeds. A file of
    # its own under lua/plugins rather than an edit to one of Omarchy's, so a
    # user who wants it gone deletes one file -- and written only when it is
    # absent, for the reason the seed above states: every .lua under
    # lua/plugins is read as a plugin spec, and clobbering one somebody wrote
    # is not this module's to do. Every spec below is the same shape, through
    # nvimSpec; each is its own file so a machine that already has nixd.lua
    # from #630 still gains the ones added since.
    home.activation.nixarchyNixdNeovim = lib.mkIf (languageServer && cfg.neovim != "off") (nvimSpec {
      file = "nixd.lua";
      because = "programs.nixarchy.languageServer";
      said = "pointed Neovim at nixd, which knows this machine's flake";
      text = ''
        return {
          {
            "neovim/nvim-lspconfig",
            opts = {
              servers = {
                nixd = {
                  cmd = { "nixd" },
                  settings = { nixd = vim.json.decode([==[${builtins.toJSON nixdSettings}]==]) },
                },
              },
            },
          },
        }
      '';
    });

    # ---- #656, #657: the grammar, and format on save with what CI runs ----
    #
    # The nixd settings the issue asked for beyond these -- diagnostics
    # exclusions, failure handling, eval workers -- are not nixd settings:
    # nixd 2.x reads `nixpkgs`, `formatting`, `options` and
    # `diagnostic.suppress` and nothing else (nixd/lib/Controller/
    # Configuration.cpp). Formatting through the LSP is already in
    # nixdSettings. What was genuinely missing is here.
    home.activation.nixarchyNeovimNix = lib.mkIf (languageServer && cfg.neovim != "off") (nvimSpec {
      file = "nixarchy-nix.lua";
      because = "programs.nixarchy.languageServer";
      said = "gave Neovim the nix grammar and format-on-save with ${nixFormatter}";
      text = ''
        return {
          -- The grammar. nvim-treesitter compiles it with the tree-sitter CLI
          -- and the C compiler programs.nixarchy.languageServer puts on PATH.
          { "nvim-treesitter/nvim-treesitter", opts = { ensure_installed = { "nix" } } },
          -- Format on save with the tool `nix fmt` runs, so the editor and CI
          -- agree by construction. `optional`: extends conform if LazyVim
          -- loaded it, and does nothing if you removed it.
          {
            "stevearc/conform.nvim",
            optional = true,
            opts = { formatters_by_ft = { nix = { "${nixFormatter}" } } },
          },
        }
      '';
    });

    # ---- #660: the project environment, from inside the editor -------------
    #
    # devenv activates on `cd`, through a SHELL hook -- `devenv hook bash|zsh|
    # fish` in interactiveShellInit, not direnv (the manual is explicit that
    # running both would have each try to own the environment). So Neovim
    # started from a terminal already inside the project inherits it, and
    # Neovim started from the app launcher, or told to `:cd` into a project it
    # was not launched from, does not: the LSP and the formatter then see the
    # machine's toolchain rather than the project's, quietly and with no error.
    #
    # `:DevenvShell` is the half the shell hook cannot reach. Gated on the
    # devenv service rather than on the editor, because a machine that never
    # turned devenv on has no project environment for this to enter.
    home.activation.nixarchyNeovimDevenv =
      lib.mkIf (osConfig.programs.nixarchy.services.devenv.enable or false && cfg.neovim != "off")
        (nvimSpec {
          file = "nixarchy-devenv.lua";
          because = "programs.nixarchy.services.devenv";
          said = "gave Neovim :DevenvShell for this project's environment";
          text = ''
            return {
              -- :DevenvShell enters this project's devenv in the running
              -- instance, so the LSP and the formatter see the project's
              -- toolchain. :NixDevelop and :NixShell come with it for flakes
              -- that are not devenv projects.
              { "figsoda/nix-develop.nvim", event = "VeryLazy" },
            }
          '';
        });

    # ---- #658: sops files, from the editor ---------------------------------
    #
    # Gated on a secret being declared, not on the editor: the machine that
    # declares none must gain nothing, which is the inertness tests/options.nix
    # asserts for sops-nix itself. <leader>k rather than the <leader>e/<leader>d
    # pair the source config used, because <leader>e is neo-tree in the config
    # this module seeds and <leader>d is LazyVim's debug group.
    home.activation.nixarchyNeovimSops = lib.mkIf (secretsInUse && cfg.neovim != "off") (nvimSpec {
      file = "nixarchy-sops.lua";
      because = "a secret is declared under sops.secrets";
      said = "gave Neovim :SopsDecrypt and :SopsEncrypt; docs/manual/secrets.md says where the plaintext goes";
      text = ''
        return {
          {
            "prismatic-koi/nvim-sops",
            event = { "BufReadPre" },
            keys = {
              { "<leader>k", "", desc = "+secrets (sops)" },
              { "<leader>kd", vim.cmd.SopsDecrypt, desc = "Decrypt this file in place" },
              { "<leader>ke", vim.cmd.SopsEncrypt, desc = "Encrypt this file in place" },
            },
            opts = function()
              -- The identity `nixarchy secret new --user` made, when there is
              -- one. A system secret is encrypted to the host's SSH key, which
              -- only root can read: add your own age key as a recipient in
              -- .sops.yaml to edit those from here.
              local id = vim.fn.expand("~/.local/share/nixarchy/secrets/identity.txt")
              return { defaults = { ageKeyFile = vim.fn.filereadable(id) == 1 and id or nil } }
            end,
          },
        }
      '';
    });

    # ---- #659: the AI plugins follow the AI tools you chose -----------------
    #
    # One file per selected agent, each importing LazyVim's sidekick extra
    # (lazy.nvim loads it once) and adding one <leader>a key for its own tool.
    # Per tool rather than one file listing all of them, because a file is
    # written once: an agent selected later still gets its spec, and the one
    # failure that matters -- a spec for an agent the user never installed --
    # cannot happen, because nothing writes one.
    home.activation."nixarchyNeovimAi-claude-code" = aiSpec "claude-code";
    home.activation."nixarchyNeovimAi-codex" = aiSpec "codex";
    home.activation."nixarchyNeovimAi-gemini-cli" = aiSpec "gemini-cli";
    home.activation."nixarchyNeovimAi-opencode" = aiSpec "opencode";

    # <leader>o: the local model. pi is the agent modules/local-ai.nix already
    # points at Ollama by default (nixarchyPiDefaultModel), so the offline path
    # is the same extra with a different tool -- small, private, free, and
    # reachable by muscle memory when the network is not. No third-party
    # plugin, and therefore nothing to pin at every bump; a plugin that talks
    # to Ollama directly goes in programs.nixarchy.neovimSpecs and reads
    # OLLAMA_ENDPOINT.
    home.activation.nixarchyNeovimAiLocal = lib.mkIf (piOn && cfg.neovim != "off") (nvimSpec {
      file = "nixarchy-ai-local.lua";
      because = "programs.nixarchy.localAi points pi at the local model";
      said = "gave Neovim <leader>o for the local model, through pi";
      text = ''
        return {
          ${sidekickSpec}
            keys = {
              { "<leader>o", "", desc = "+local ai (pi, offline)", mode = { "n", "v" } },
              { "<leader>oo", function() require("sidekick.cli").toggle({ name = "pi", focus = true }) end, desc = "Toggle pi" },
              { "<leader>ot", function() require("sidekick.cli").send({ name = "pi", msg = "{this}" }) end, mode = { "n", "x" }, desc = "Send this to pi" },
              { "<leader>ov", function() require("sidekick.cli").send({ name = "pi", msg = "{selection}" }) end, mode = { "x" }, desc = "Send selection to pi" },
              { "<leader>op", function() require("sidekick.cli").prompt({ name = "pi" }) end, mode = { "n", "x" }, desc = "Prompt pi" },
            },
          },
        }
      '';
    });

    # The user's own specs, through the same helper and under the same rules.
    home.activation.nixarchyNeovimSpecs = lib.mkIf (cfg.neovimSpecs != { } && cfg.neovim != "off") (
      lib.hm.dag.entryAfter [ "writeBoundary" ] (
        lib.concatStrings (
          lib.mapAttrsToList (
            name: text:
            nvimSpecScript {
              file = "${name}.lua";
              because = "programs.nixarchy.neovimSpecs.${name}";
              said = "wrote your ${name} spec for Neovim";
              inherit text;
            }
          ) cfg.neovimSpecs
        )
      )
    );

    # Why: docs/internals/modules/home.md#provider-files-for-the-local-model-when-the-system
    home.activation.nixarchyOpencodeProvider =
      lib.mkIf (localAi.enable && builtins.elem "opencode" localAi.agents)
        (mergeJson {
          what = "the local model";
          file = "\${XDG_CONFIG_HOME:-$HOME/.config}/opencode/opencode.json";
          json = pkgs.writeText "opencode-provider.json" (
            builtins.toJSON {
              "$schema" = "https://opencode.ai/config.json";
              provider.ollama = {
                npm = "@ai-sdk/openai-compatible";
                name = "Ollama (local)";
                options.baseURL = localAi.resolved.endpoint or "";
                models.${localAi.model} = {
                  name = localAi.model;
                  limit = {
                    context = if localAi.contextWindow != null then localAi.contextWindow else 32768;
                    output = 8192;
                  };
                };
              };
            }
          );
        });

    # Why: docs/internals/modules/home.md#pi-keeps-its-configuration-in-pi-agent-not-under-x
    home.activation.nixarchyPiProvider = lib.mkIf piOn (mergeJson {
      what = "the local model";
      file = "$HOME/.pi/agent/models.json";
      json = pkgs.writeText "pi-provider.json" (
        builtins.toJSON {
          providers.ollama = {
            baseUrl = localAi.resolved.endpoint or "";
            api = "openai-completions";
            # Ignored by Ollama, but pi requires the field to be present.
            apiKey = "ollama";
            # pi sends system instructions in the `developer` role to
            # reasoning-capable models. Ollama -- like vLLM and SGLang --
            # rejects a role it does not know, and every request then fails
            # with an error that does not name the cause.
            compat.supportsDeveloperRole = false;
            models = [
              {
                id = localAi.model;
                contextWindow = if localAi.contextWindow != null then localAi.contextWindow else 32768;
                maxTokens = 8192;
              }
            ];
          };
        }
      );
    });

    # settings.json is where pi reads defaultProvider/defaultModel, and it is
    # also where omarchy-theme-set-pi writes the theme -- with
    # `jq '.theme = ...'`, an in-place merge that preserves every other key.
    #
    # So it cannot be a home-manager symlink: theme-set would try to mv over a
    # read-only store path and fail on every theme change. It is seeded instead,
    # by the activation below, and only when absent -- after which it belongs to
    # the user and to theme-set, and nothing here touches it again.
    home.activation.nixarchyPiDefaultModel = lib.mkIf piOn (
      lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        settings="$HOME/.pi/agent/settings.json"
        if [ ! -e "$settings" ]; then
          run mkdir -p "$HOME/.pi/agent"
          run install -m 0644 ${
            pkgs.writeText "pi-settings.json" (
              builtins.toJSON {
                defaultProvider = "ollama";
                defaultModel = localAi.model;
              }
            )
          } "$settings"
          echo "nixarchy: pointed pi at the local model (${localAi.model})"
        fi
      ''
    );

    programs.nixarchy = {
      defaultPluginSet = {
        # The rebuild panel (#765 PR 5), and the only one whose source is in
        # this repository rather than a flake input: it reads the
        # nixarchy-rebuild unit that nixarchy-apply --detach starts, and the two
        # cannot be allowed to drift apart. Its widget draws nothing unless a
        # rebuild is running, so the ninth default plugin is not a ninth icon.
        rebuild = {
          id = "nixarchy.rebuild";
          src = ../pkgs/rebuild-panel;
          # wl-copy handles Copy log; nixarchy-apply and nixarchy-rebuild-state
          # are already on the session PATH from apps.nix.
          packages = [
            pkgs.wl-clipboard
          ];
        };
        # The package manager panel, on wherever nixarchy is (#766).
        pkg = {
          id = "nixarchy.pkg";
          src = inputs.nixarchy-pkg.packages.${pkgs.stdenv.hostPlatform.system}.default;
        };
        # Flatpak & Snap from the menu, on wherever nixarchy is (#912). Its CLI
        # uses curl, jq and nix-instantiate from the base system, like pkg's.
        flatsnap = {
          id = "nixarchy.flatsnap";
          src = inputs.nixarchy-flatsnap.packages.${pkgs.stdenv.hostPlatform.system}.default;
        };
        # nixarchy-menu, the Raycast-style replacement for the Omarchy menu
        # (#946), installed by default but turned on only when
        # `menu.default = "nixarchy"` (#1283); `defaultPlugins.menu = false`
        # removes it. It is a clone of
        # omarchy.menu, so it keeps that plugin's bar slot (placement "") and
        # the hook below turns any other omarchy.menu clone off before it.
        # voxtype is optional; the plugin finds it on PATH when present.
        menu = {
          id = "nixarchy.menu";
          # Its bar button wears the snowflake, like omarchy.menu's
          # (pkgs/omarchy/menu-bar-widget.qml, #1053). PNG: quickshell has no SVG plugin.
          src =
            let
              snowflakeButton = ''
                fontFamily: "omarchy"
                      labelVisible: false
                      Image {
                        anchors.centerIn: parent
                        source: "file://${pkgs.nixos-icons}/share/icons/hicolor/256x256/apps/nix-snowflake.png"
                        readonly property int side: Math.round(button.fontSize * 1.3)
                        sourceSize.width: side
                        sourceSize.height: side
                        width: side
                        height: side
                        smooth: true
                        mipmap: true
                        opacity: button.dimmed ? 0.45 : 1
                      }'';
            in
            pkgs.applyPatches {
              name = "nixarchy-menu";
              src = inputs.nixarchy-menu.packages.${pkgs.stdenv.hostPlatform.system}.plugin;
              postPatch = ''
                substituteInPlace BarWidget.qml --replace-fail 'fontFamily: "omarchy"' '${snowflakeButton}'
                # Its search merges rows with the stock menu's patched file (#1314).
                sed -i -E 's#file:///nix/store/[a-z0-9]{32}-omarchy-menu-model/MenuModel\.js#file://${menuModelSrc}/shell/plugins/menu/MenuModel.js#' providers/OmarchyMenu.qml
                grep -qF 'file://${menuModelSrc}/shell/plugins/menu/MenuModel.js' providers/OmarchyMenu.qml
              '';
            };
          placement = "";
          packages = [
            pkgs.python3
            pkgs.jq
            pkgs.fd
            pkgs.wl-clipboard
            pkgs.xdg-utils
            pkgs.libnotify
            pkgs.curl
            pkgs.wtype
          ];
        };
        # Wherever podman is on -- the Services row or Boxes -- and nowhere
        # else: a podman panel with no podman behind it is a broken panel.
        # `or false` also covers standalone Home Manager, whose osConfig is null.
        podman = {
          id = "nixarchy.podman";
          src = inputs.nixarchy-podman.packages.${pkgs.stdenv.hostPlatform.system}.default;
          gate = osConfig.virtualisation.podman.enable or false;
        };
        # Wherever nixarchy installs gliff, and nowhere else: the same decision as
        # the one that installs gliff (modules/nixos.nix preinstalls).
        gliff-manager = {
          id = "nixarchy.gliff-manager";
          src = inputs.nixarchy-gliff-manager.packages.${pkgs.stdenv.hostPlatform.system}.default;
          gate =
            (osConfig.programs.nixarchy.preinstalls or false)
            && !(builtins.elem "gliff" (osConfig.programs.nixarchy.preinstallsExclude or [ ]));
        };
        # The GitLab pipelines panel, on wherever nixarchy is, with the CLI it
        # drives and the python its gitlab.py runs on (#770).
        gitlab = {
          id = "olafkfreund.gitlab-pipelines";
          src = gitlabPipelines;
          packages = [
            pkgs.glab
            pkgs.python3
            pkgs.xdg-utils
          ];
        };
        # The GitHub Actions panel, the same way, with gh (#772).
        github = {
          id = "olafkfreund.github-actions";
          src = githubActions;
          # Why: the binding beside githubActions, which says why this cannot
          # come from `src`.
          packages = githubActionsDeps;
        };
        # The herdr sessions widget, with herdr itself and the tools its
        # herdr-sessions script calls (#771).
        # Hyprforge (#1059), a Hyprland settings studio. It saves to
        # ~/.config/hypr/hyprforge.lua, which the session loads through a line
        # pkgs/omarchy adds to the store hyprland.lua; Connect alone would not.
        hyprforge = {
          id = "nixarchy.hyprlandsettings";
          renamedFrom = "aziz.hyprforge";
          src = hyprforgePlugin;
          # lua 5.4 (what Arch ships, and upstream targets) runs baseline.lua;
          # cmp checks a write; notify-send and wl-copy/wl-paste back its toasts
          # and profile sharing.
          packages = [
            pkgs.lua5_4
            pkgs.diffutils
            pkgs.libnotify
            pkgs.wl-clipboard
          ];
        };
        herdr = {
          id = "nixarchy.herdr";
          src = herdrSessions;
          packages = [
            # Stable lacks herdr. Prefer the consumer's CLI when it exists;
            # only the missing tool comes from Hyprland's nixpkgs pin. Not
            # inputs.nixpkgs: the installer template's `follows` makes that
            # the user's 26.05 too (#1200). Hyprland's pin is never followed
            # and stays unstable, as hyprPkgs in nixos.nix relies on.
            (pkgs.herdr
              or inputs.hyprland.inputs.nixpkgs.legacyPackages.${pkgs.stdenv.hostPlatform.system}.herdr
            )
            pkgs.jq
            pkgs.iproute2
          ];
        };
        # The Distrobox panel wherever Boxes are on, which is also where
        # distrobox itself and the templates file are (#766 PR D).
        distrobox = {
          id = "nixarchy.distrobox";
          src = distroboxPanel;
          gate = osConfig.programs.nixarchy.services.boxes.enable or false;
        };
        # The MicroVMs panel, on wherever nixarchy is: gated like the Sandbox
        # rows it replaces, whose `nixarchy-vm --check` always succeeds (#766).
        microvm = {
          id = "nixarchy.microvm";
          src = inputs.nixarchy-microvm.packages.${pkgs.stdenv.hostPlatform.system}.default;
        };
        # The Dev environments panel wherever devenv is, the way Podman
        # follows podman (#802): the panel lists, creates and enters devenv
        # projects, and with no devenv behind it there is nothing to list and
        # nothing it could create. `packages` carries the CLI it drives --
        # `nixarchy-devenv`, which is also what `nixarchy dev` dispatches to.
        devenv = {
          id = "nixarchy.devenv";
          src = inputs.nixarchy-devenv.packages.${pkgs.stdenv.hostPlatform.system}.plugin;
          gate = osConfig.programs.nixarchy.services.devenv.enable or false;
          packages = [ inputs.nixarchy-devenv.packages.${pkgs.stdenv.hostPlatform.system}.cli ];
        };
        # The Plugin Browser: Add Plugin opens it (#913). It audits a marketplace
        # plugin in bubblewrap before a disabled, commit-pinned install, and the
        # audit fails closed without bwrap -- so bubblewrap comes with it, on the
        # per-user profile the audit's fixed PATH already includes.
        plugin-browser = {
          id = "io.github.olafkfreund.nixarchy-plugin-browser";
          src = inputs.nixarchy-plugin-browser.packages.${pkgs.stdenv.hostPlatform.system}.plugin;
          packages = [
            inputs.nixarchy-plugin-browser.packages.${pkgs.stdenv.hostPlatform.system}.cli
            pkgs.bubblewrap
          ];
        };
        # The runtime theme engine is enabled by the NixOS module; Nixarchy's
        # default-plugin owner installs this manifest exactly once.
        omatheme = {
          id = "io.github.nobledoodle.omarchroma";
          src =
            inputs.nixarchy-omatheme.packages.${pkgs.stdenv.hostPlatform.system}.omarchroma-plugin.override
              {
                engine =
                  osConfig.programs.nixarchyThemeEngine.package
                    or (import ../pkgs/theme-engine.nix { inherit inputs pkgs; });
              };
        };
        # The ai-mirror widget, on every machine (#773): it shows when an agent
        # is watching or driving, draws the confirm dialog, and a click stops a
        # live grant. No agent is connected to ai-mirror by this; see
        # programs.nixarchy.aiMirror.mcp. Why: spec/2026-09-22-773-ai-mirror-default.md
        ai-mirror = {
          id = "olafkfreund.ai-mirror";
          src = inputs.ai-mirror.packages.${pkgs.stdenv.hostPlatform.system}.plugin;
        };
      };

      # A user running ai-mirror's own module already declares that plugin, by
      # the same manifest id; two entries fight over one link and ours would
      # override the pin they chose, rewriting the watched plugins directory on
      # every activation (#710). So ours defaults off there -- theirs wins, and
      # `defaultPlugins.ai-mirror = true` still forces ours. NOT a `gate`: a
      # gate means "on wherever its feature is", which ai-mirror is not; it is
      # on everywhere, except where you run it yourself.
      defaultPlugins.ai-mirror = lib.mkDefault (!(config.programs.ai-mirror.enable or false));

      # Why: docs/internals/modules/home.md#the-default-plugins-are-on-from-the-first-login
      plugins = lib.mapAttrs' (
        _: p: lib.nameValuePair p.id { src = lib.mkDefault p.src; }
      ) resolvedDefaults;
    };

    # Turned on through the running shell's own writer, never by editing
    # shell.json: the shell rewrites that whole file from memory, so a second
    # writer loses updates. The marker is written only once the enable worked.
    xdg.configFile = {
      "omarchy/hooks/post-boot.d/seed-mimeapps" = {
        executable = true;
        text = ''
          #!/usr/bin/env bash
          exec ${seedMimeapps}/bin/nixarchy-seed-mimeapps ${omarchyPath}/config/hyprland-mimeapps.list ${config.xdg.configHome}/hyprland-mimeapps.list
        '';
      };
      "omarchy/hooks/post-boot.d/default-plugins" = lib.mkIf (resolvedDefaults != { }) {
        executable = true;
        text = ''
          #!/usr/bin/env bash
          export PATH=${
            lib.makeBinPath [
              cfg.package
              pkgs.jq
              pkgs.coreutils
              pkgs.systemd
            ]
          }:$PATH
          state="''${XDG_STATE_HOME:-$HOME/.local/state}/nixarchy/enabled-once"
          # Enabling makes the shell reload its plugins, which can outlast
          # upstream's 2 s IPC budget; this runs in the background, so wait.
          export OMARCHY_SHELL_IPC_TIMEOUT=''${OMARCHY_SHELL_IPC_TIMEOUT:-30s}

          # A default whose id changed: its once-marker and the user's on/off move
          # to the new id (#1391). shell.json is read, never written.
          declare -A renamed=(${
            lib.concatMapStringsSep " " (
              p: "[${lib.escapeShellArg p.id}]=${lib.escapeShellArg p.renamedFrom}"
            ) (lib.filter (p: p.renamedFrom != "") (lib.attrValues resolvedDefaults))
          })
          cfgjson="''${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/shell.json"
          retired=()
          for new in "''${!renamed[@]}"; do
            old=''${renamed[$new]}
            [ -e "$state/$old" ] && [ ! -e "$state/$new" ] || continue
            jq -e --arg id "$old" \
              'any(.plugins[]?; (if type == "object" then .id else . end) == $id)' \
              "$cfgjson" >/dev/null 2>&1
            case $? in
              0) rm -f "$state/$old"; retired+=("$old") ;; # on: enabled below as a new default
              1) mkdir -p "$state"; mv "$state/$old" "$state/$new" ;; # off: stays off
            esac # unreadable: left for the next login
          done

          todo=()
          for id in ${lib.escapeShellArgs enableOnceIds}; do
            [ -e "$state/$id" ] || todo+=("$id")
          done
          plugins="''${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/plugins"
          # A clone nixarchy enabled (its marker names the plugin it replaces)
          # that is no longer declared and whose files are gone: removing the
          # files never ran the shell's restore, so the source is still off
          # and nothing replaces it -- put it back (#946).
          declared=${lib.escapeShellArg (" " + lib.concatStringsSep " " defaultIds + " ")}
          gone=()
          for marker in "$state"/*; do
            [ -f "$marker" ] || continue
            id=''${marker##*/}
            case "$declared" in *" $id "*) continue ;; esac
            [ -n "$(head -n1 "$marker")" ] && [ ! -e "$plugins/$id" ] && gone+=("$id")
          done
          [ ''${#todo[@]} -gt 0 ] || [ ''${#gone[@]} -gt 0 ] || exit 0

          # The shell may still be starting. No answer means next login.
          for _ in $(seq 120); do
            omarchy-shell shell ping >/dev/null 2>&1 && break
            sleep 1
          done
          omarchy-shell shell ping >/dev/null 2>&1 || exit 0
          omarchy-shell shell rescanPlugins >/dev/null 2>&1 || true
          for old in "''${retired[@]}"; do
            omarchy-plugin-disable "$old" 2>&1 | systemd-cat -t nixarchy-default-plugins || true
          done

          for id in "''${gone[@]}"; do
            src=$(head -n1 "$state/$id")
            # Beside the clone's orphaned bar entry, so the source takes its
            # place; anywhere if that entry is gone too.
            if out=$(omarchy-plugin-enable "$src" --before "$id" 2>&1) ||
              out=$(omarchy-plugin-enable "$src" 2>&1); then
              omarchy-plugin-disable "$id" 2>&1 | systemd-cat -t nixarchy-default-plugins || true
              rm -f "$state/$id"
            else
              printf '%s: %s\n' "$src" "$out" | systemd-cat -t nixarchy-default-plugins
            fi
          done

          # The bar section each is enabled into; "" keeps a clone in the
          # slot of the plugin it replaces (#946).
          declare -A placement=(${
            lib.concatMapStringsSep " " (p: "[${lib.escapeShellArg p.id}]=${lib.escapeShellArg p.placement}") (
              lib.attrValues resolvedDefaults
            )
          })

          mkdir -p "$state"
          # An unreadable list is not an empty one: read as "nothing enabled",
          # rivals were never turned off before ours went on. Stop, and the
          # once-markers make the next login try again (#1276).
          # Its own UTF-8 locale: Quickshell prints the Qt locale warning on
          # stdout, ahead of the JSON (AGENTS.md §13).
          if ! list=$(LC_ALL=C.UTF-8 omarchy-plugin-list --json 2>/dev/null) ||
            ! jq -e 'type == "array"' <<<"$list" >/dev/null 2>&1; then
            echo "could not read the plugin list; trying again at next login" |
              systemd-cat -t nixarchy-default-plugins
            exit 0
          fi
          for id in "''${todo[@]}"; do
            # A real directory here is a hand install, and activation leaves
            # it in place of ours (see the plugins activation above).
            if [ -e "$plugins/$id" ] && [ ! -L "$plugins/$id" ]; then
              printf '%s is a hand install; rm -rf %s and log in again to use the declared one\n' \
                "$id" "$plugins/$id" | systemd-cat -t nixarchy-default-plugins
            fi
            # A clone of a first-party plugin must be the only one: any other
            # enabled clone of the same source goes off BEFORE ours is
            # enabled, because turning one off restores the source (#946).
            src=$(jq -r --arg id "$id" 'first(.[] | select(.id == $id) | .clonedFrom // "") // ""' <<<"$list")
            others=""
            if [ -n "$src" ]; then
              others=$(jq -r --arg id "$id" --arg src "$src" \
                '.[] | select(.clonedFrom == $src and .id != $id and .enabled) | .id' <<<"$list")
            fi
            enabled=""
            if jq -e --arg id "$id" 'any(.[]; .id == $id and .enabled)' <<<"$list" >/dev/null; then
              enabled=1
            fi
            if [ -n "$enabled" ] && [ -z "$others" ]; then
              printf '%s\n' "$src" >"$state/$id"
              continue
            fi
            while IFS= read -r other; do
              [ -n "$other" ] || continue
              omarchy-plugin-disable "$other" 2>&1 | systemd-cat -t nixarchy-default-plugins || true
            done <<<"$others"
            # Already on (a hand install, say) with a rival that was just
            # turned off: enabling ours again takes the source back off, and
            # with no placement it stays where it is.
            if [ -n "$enabled" ]; then
              set -- "$id"
            elif [ -n "''${placement[$id]:-}" ]; then
              set -- "$id" "''${placement[$id]}"
            else
              set -- "$id"
            fi
            if out=$(omarchy-plugin-enable "$@" 2>&1); then
              printf '%s\n' "$src" >"$state/$id"
            else
              printf '%s: %s\n' "$id" "$out" | systemd-cat -t nixarchy-default-plugins
            fi
          done
        '';
      };

      # Why: docs/internals/pkgs/patching.md#user-file-migrations-1610
      "omarchy/hooks/post-boot.d/user-migrations" = {
        enable = osConfig.programs.nixarchy.enable or false;
        executable = true;
        text = ''
          #!/usr/bin/env bash
          export NIXARCHY_USER_MIGRATIONS=${cfg.package.passthru.userMigrations}
          export NIXARCHY_NEOVIM=${lib.escapeShellArg cfg.neovim}
          export PATH=${
            lib.makeBinPath [
              pkgs.gawk
              cfg.package
              pkgs.jq
              pkgs.coreutils
              pkgs.systemd
            ]
          }:$PATH
          exec omarchy-migrate-user
        '';
      };

      # A home seeded before #1777 pins ids installed here under another name, and
      # the dock drops those silently. Repaired through the dock's own writer, and
      # checked against the running shell, which rewrites shell.json (#2068).
      "omarchy/hooks/post-boot.d/dock-pins" = {
        enable = osConfig.programs.nixarchy.enable or false;
        executable = true;
        text = ''
          #!/usr/bin/env bash
          export PATH=${
            lib.makeBinPath [
              cfg.package
              pkgs.jq
              pkgs.coreutils
              pkgs.systemd
            ]
          }:$PATH
        ''
        + builtins.readFile ./dock-pins.sh;
      };

      "omarchy/hooks/post-boot.d/theme-fallback" = {
        enable = osConfig.programs.nixarchy.enable or false;
        executable = true;
        text = ''
          #!/usr/bin/env bash
          export PATH=${
            lib.makeBinPath [
              pkgs.libnotify
              pkgs.coreutils
            ]
          }:$PATH
          marker="$HOME/.local/state/nixarchy/theme-fallback"
          [ -f "$marker" ] || exit 0
          mapfile -t lines < "$marker"
          old=''${lines[0]:-}
          new=''${lines[1]:-}
          if notify-send "Theme changed: '$old' is no longer installed, so '$new' is in use. Pick another with Super + Shift + Ctrl + Space."; then
            rm -- "$marker"
          fi
        '';
      };

      "omarchy/hooks/post-boot.d/fcitx5-glyphs" = {
        enable = osConfig.programs.nixarchy.enable or false;
        executable = true;
        text = ''
          #!/usr/bin/env bash
          export PATH=${
            lib.makeBinPath [
              cfg.package
              pkgs.gnused
              pkgs.coreutils
            ]
          }:$PATH
          dir="$HOME/.local/share/fcitx5/themes/omarchy"
          [ -f "$dir/theme.conf" ] || exit 0
          while IFS= read -r name; do
            if [ ! -e "$dir/$name" ]; then
              exec omarchy-theme-set-fcitx5
            fi
          done < <(sed -n 's/^Image=//p' "$dir/theme.conf")
        '';
      };

      # #1625: activation's stdout lands in the journal under the NixOS module, so this
      # is what a person actually sees.
      "omarchy/hooks/post-boot.d/mise-notice" = {
        enable = osConfig.programs.nixarchy.enable or false;
        executable = true;
        text = ''
          #!/usr/bin/env bash
          exec ${cfg.package}/bin/omarchy-mise-unshadow --notify
        '';
      };

      # Why: docs/internals/modules/home.md#same-extension-point-on-the-other-hook-omarchy-alr
      "omarchy/hooks/post-boot.d/config-repo" = {
        executable = true;
        text = ''
          #!/usr/bin/env bash

          # --exec makes these clickable, which is the whole reason a notification
          # works here at all: acting on it is one click when the user is ready,
          # and ignoring it costs them nothing.
          if ${cfg.package}/bin/nixarchy-config-repo --check; then
            ${cfg.package}/bin/omarchy-notification-send \
              -u normal \
              "Back up your NixOS configuration" \
              "Everything this machine is lives in one uncommitted directory. Click to set up a backup." \
              --exec ${cfg.package}/bin/omarchy-launch-floating-terminal-with-presentation \
                ${cfg.package}/bin/nixarchy-config-repo
          elif ${cfg.package}/bin/nixarchy-config-repo --check-drift; then
            ${cfg.package}/bin/omarchy-notification-send \
              -u normal \
              "Your configuration has drifted from its backup" \
              "Changes made here have not been pushed for a while. Click to commit and push them." \
              --exec ${cfg.package}/bin/omarchy-launch-floating-terminal-with-presentation \
                ${cfg.package}/bin/nixarchy-config-repo --drift
          fi
        '';
      };
    };

    # A switch must preserve the live generation until the user restarts it.
    # Home Manager activation has a restricted PATH, not the desktop's PATH.
    # Activation runs under `set -e`: a failed sync must not fail the switch.
    # --current: a different live tree gets one restart offer; only a NixOS tree is one a restart reaches (#1306).
    home.activation.nixarchySyncSession = lib.hm.dag.entryAfter [ "reloadSystemd" "nixarchySeed" ] ''
      if ${pkgs.systemd}/bin/systemctl --user is-active --quiet graphical-session.target; then
        PATH="${cfg.package}/bin:${lib.makeBinPath cfg.package.passthru.runtimeDeps}:$PATH" \
          run ${cfg.package}/bin/nixarchy-shell-session sync --if-running${
            lib.optionalString (osConfig != null) " --current ${omarchyPath}"
          } \
          || echo "nixarchy: could not synchronize the running desktop; restart the shell to pick up this generation" >&2
      fi
    '';

    # No systemd unit for the shell. Upstream starts it from Hyprland itself:
    #
    #   default/hypr/autostart.lua
    #   hl.on("hyprland.start", function() hl.exec_cmd("omarchy-launch-shell") end)
    #
    # A graphical-session.target unit runs before the compositor is up, and
    # omarchy-launch-shell responds to that by exiting 0 -- see its
    # compositor_alive() guard. The unit therefore "succeeded" while starting
    # nothing, and duplicated a launch Hyprland was already doing correctly.

    # The declared half of boxes (#257; the imperative half is `distrobox`
    # itself, installed by modules/services/boxes.nix). `machines` came over
    # from the NixOS side above; everything else here is what turns it into
    # containers Home Manager's own module actually writes.
    # One `programs` block, not three keys. statix refuses a third top-level
    # programs.* assignment as a repeated key -- main has two and is clean --
    # so voice's switch nests here beside distrobox's.
    #
    # The bridge itself (#774): the machine's switch, read the way every gated
    # default reads one. Voice's own settings are left alone; desktop control,
    # the wake word and the notification log all start off upstream, and
    # restating them would be a second place to change.
    programs = {
      omarchy-voice.enable = lib.mkDefault (osConfig.programs.nixarchy.voice.enable or false);

      distrobox = lib.mkIf boxes.enable {
        # Scalars, so mkDefault throughout -- see the header of
        # modules/services/default.nix. This is Home Manager's option, not
        # ours, but the same Mode A reasoning holds: someone who already set
        # programs.distrobox by hand in their own home-manager config keeps
        # their definition, and this yields to it. `containers` is the one
        # attrset here and stays plain assignment for the same reason -- see
        # that file's header for why mkDefault on a merging type is a bug
        # rather than a courtesy.
        enable = lib.mkDefault true;
        containers = boxes.machines;

        # Never `pkgs.distrobox` -- that would go through the overlay/plain
        # nixpkgs pkgs this file already has and add a SECOND profile entry for
        # the same package modules/services/boxes.nix already put in
        # environment.systemPackages. `null` here means Home Manager's module
        # installs nothing: one copy of distrobox, reached the way its own
        # comment requires -- by bare name, through
        # /run/current-system/sw/bin, never a store path.
        package = lib.mkDefault null;

        # Why: docs/internals/modules/home.md#left-at-home-managers-own-default-everywhere-else-
        enableSystemdUnit = lib.mkDefault false;
      };
    };

    # After= is ORDERING, not readiness: PipeWire is socket activated and a
    # source can still be unavailable when the daemon starts. This makes the
    # common case right and does not make the race impossible. No restart loop
    # until a real machine shows one is needed -- a restart loop hides the
    # failure it papers over.
    # mkIf, and it is not decoration. Written unconditionally this creates the
    # `voxtype` unit attribute even on a machine with dictation OFF, because an
    # attribute path is enough to bring the unit into existence -- the module's
    # own `mkIf cfg.enable` produces nothing, and this produced a half a unit
    # beside it. Measured: `unit=yes` with `dictation.enable = false`. That is
    # a Mode A break, and the kind AGENTS.md means by "the off state is the one
    # a refactor breaks quietly".
    # Guarded on the option NAME as well as the switch: with no
    # services.voxtype there is no module to order, and this alone would create
    # a unit carrying an After= and no ExecStart.
    systemd.user.services.voxtype = lib.mkIf (
      (options.services ? voxtype) && (osConfig.programs.nixarchy.dictation.enable or false)
    ) { Unit.After = [ "pipewire.service" ]; };
  };
}
