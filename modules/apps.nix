inputs:
{
  config,
  lib,
  nixarchyPkgs,
  pkgs,
  ...
}:
let
  cfg = config.programs.nixarchy;
  isEdge = import ../pkgs/omarchy/is-quattro.nix lib cfg.package.version;
  apps = import ../data/apps.nix;
  # Quattro 3592a45 moved the dictation engines out of Setup > Default. Asked of the
  # menu, not the version. Not lib.hasInfix: its regex overflows CI's nix (#2281).
  menuIdOf =
    app:
    let
      menu = builtins.readFile "${cfg.package.src or inputs.omarchy}/default/omarchy/omarchy-menu.jsonc";
      moved = lib.replaceStrings [ "setup.default.dictation." ] [ "setup.dictation.engine." ] app.menuId;
    in
    if moved != app.menuId && lib.replaceStrings [ "\"${moved}\"" ] [ "" ] menu != menu then
      moved
    else
      app.menuId;
  carried =
    (import ../pkgs/cargo-system-libs.nix {
      inherit lib;
      prev = pkgs;
    }).packages;

  # Same gate modules/services/boxes.nix itself applies -- the menu rows
  # below must not exist at all (not just be hidden) when boxes are off, the
  # same "Nix-level: lib.optionalAttrs cfg.enable" #226 already established
  # for sandboxes.
  boxesEnabled = cfg.enable && cfg.services.boxes.enable;
  # The Podman panel's row, by the same rule: podman is on through the
  # Services row or through Boxes, and without it the row must not exist.
  podmanEnabled = cfg.enable && config.virtualisation.podman.enable;
  # #802: the Dev environments row exists where its panel does, which is
  # where the devenv service is -- the same shape as podmanEnabled.
  devenvEnabled = cfg.enable && cfg.services.devenv.enable;

  # Why: docs/internals/modules/apps.md#the-command-each-app-puts-on-path-so-the-menu-can-
  #
  # `binary` first, and until #942 it was read NOWHERE. The field existed, was
  # documented, had exactly one user, and did nothing: the derivation below
  # answers from `attr or name` and `meta.mainProgram`, so `android-tools`
  # answered "android-tools" and the generated row's `command -v` test named a
  # command that does not exist -- the row never dimmed on a machine with adb
  # installed, which is the precise failure its own comment was written to
  # prevent. Section 2's "a setting the tool does not read": before shipping
  # one, find the line that reads it.
  #
  # It also matters for an `option` app, which has no `attr` at all: without
  # this the fallback is the app's own name, and `command -v dictation` can
  # never match.
  appBinary =
    name: app:
    app.binary or (
      let
        path = lib.splitString "." (app.attr or name);
        probe = builtins.tryEval (
          let
            p = if app.ours or false then cfg.apps.${name}.package or null else lib.attrByPath path null pkgs;
          in
          if p == null then null else (p.meta.mainProgram or null)
        );
      in
      if probe.success && probe.value != null then probe.value else name
    );

  available = lib.filterAttrs (_: a: !(a ? unavailable)) apps;
  preinstallIds = lib.attrNames (lib.filterAttrs (_: a: a.preinstall or false) available);
  # Empty when the switch is off: there a commented row really does mean off.
  defaultOnIds = lib.optionals cfg.omarchyApps.enable preinstallIds;
  unavailable = lib.filterAttrs (_: a: a ? unavailable) apps;

  # One submodule per app. `settings` only has somewhere to go when the app is
  # a NixOS module rather than a bare package, so it is only offered there --
  # a freeform attrset with no target is a trap, not a feature.
  appModule =
    name: app:
    {
      enable = lib.mkEnableOption "${app.label} (${app.category})";

      # No `extraConfig` option here on purpose. The file the template is
      # written to is itself a NixOS module, so arbitrary configuration can
      # sit directly beside the app selection -- strictly more capable than
      # an option, and without forcing the module system to read a freeform
      # attrset's structure to learn what this module defines, which is a
      # dependency cycle.
    }
    // lib.optionalAttrs (app ? attr) {
      package = lib.mkOption {
        type = lib.types.package;
        # `ours` apps are ones nixpkgs does not carry and that nixarchy
        # packages itself; they live in the overlay's nixarchy-apps set.
        default =
          # The flake's packages never allow unfree; an unfree app of ours takes this machine's pkgs (#1613).
          if (app.ours or false) && (app.unfree or false) then
            nixarchyPkgs.nixarchy-apps.${app.attr}
          else if app.ours or false then
            inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.${app.attr}
          else
            carried.${app.attr} or pkgs.${app.attr};
        defaultText = lib.literalExpression (
          if app.ours or false then "nixarchy.packages.\${system}.${app.attr}" else "pkgs.${app.attr}"
        );
        description = "Package used for ${app.label}, with nixarchy's cargo carry applied while nixpkgs needs it (#1722). Override to pin or patch it.";
      };
    }
    // lib.optionalAttrs (app ? option) {
      settings = lib.mkOption {
        type = lib.types.attrsOf lib.types.anything;
        default = { };
        example = lib.literalExpression (
          if name == "tailscale" then ''{ useRoutingFeatures = "client"; }'' else "{ }"
        );
        description = ''
          Merged into `${lib.concatStringsSep "." app.option}`. ${app.note or ""}
        '';
      };
    };

  # Every definition below is emitted for EVERY app, with mkIf deferring the
  # condition. Filtering by `enable` first would make the set of attributes
  # this module defines depend on config -- and the module system has to know
  # which options a module defines in order to evaluate those options, so that
  # is a cycle. Static structure, lazy values.
  appModuleConfig = lib.mkMerge (
    lib.mapAttrsToList (
      name: app:
      lib.optionalAttrs (app ? option) (
        lib.mkIf cfg.apps.${name}.enable (
          lib.setAttrByPath app.option ({ enable = true; } // cfg.apps.${name}.settings)
        )
      )
    ) available
  );

  # An app for a part of Omarchy the pin may lack: its launchers would name
  # commands that are not there (#2351).
  omarchyHas = app: !(app ? needsOmarchy) || (cfg.package.${app.needsOmarchy} or false);

  # A value, not a structure, so this one may read config freely.
  appPackages = lib.concatLists (
    lib.mapAttrsToList (
      name: app:
      lib.optional ((app ? attr) && cfg.apps.${name}.enable && omarchyHas app) (
        (if app.preinstall or false then lib.lowPrio else lib.id) cfg.apps.${name}.package
      )
    ) available
  );

  needsUnfree = lib.any (name: (available.${name}.unfree or false) && cfg.apps.${name}.enable) (
    lib.attrNames available
  );

  # ── The template ────────────────────────────────────────────────────────
  # Written fully populated and fully commented out, so enabling an app is
  # uncommenting one line rather than knowing a nixpkgs attribute. A default-on
  # row reads `.enable = false`, so uncommenting it turns that app off. The `#@ id`
  # marker on each line is what nixarchy-app-enable matches on: it survives the
  # user reformatting, reordering or annotating the file, which a line-number
  # or label match would not.
  categories = lib.unique (map (a: a.category) (lib.attrValues apps));

  templateRow =
    name: app:
    let
      on = builtins.elem name defaultOnIds;
      notes = lib.filter (s: s != "") [
        (lib.optionalString on "on by default")
        (lib.optionalString (app.unfree or false) "unfree")
        # Collapsed to one line: a note with a newline in it would break out
        # of the `#` comment and make the generated file fail to parse.
        (lib.replaceStrings [ "\n" ] [ " " ] (app.note or ""))
      ];
      suffix = lib.optionalString (notes != [ ]) "  # ${lib.concatStringsSep " — " notes}";
    in
    "    # ${name}.enable = ${if on then "false" else "true"};  #@ ${name}${suffix}\n"
    + lib.optionalString (app ? option) "    #   ${name}.settings = { };  #@ ${name}.settings\n";

  # The lock and keep-the-file helpers every config writer splices in (#1789).
  writerLock = builtins.readFile ../pkgs/writer-lock.sh;

  insertMissingAppRow = ''
    # apps.nix is seeded once, so an app added to the catalogue later
    # has no row in it. Take the row from the current template and
    # put it at the top of the apps block, still commented out.
    if ! grep -qE "#@ $id([[:space:]]|\$)" "$file"; then
      row=$(grep -E "#@ $id([[:space:]]|\$)" "$tpl" 2>/dev/null | head -1 || true)
      [ -n "$row" ] || fail "no app '$id' in $file or in the catalogue"
      grep -q '^[[:space:]]*programs\.nixarchy\.apps = {' "$file" ||
        fail "$file has no 'programs.nixarchy.apps = {' line; run nixarchy-catalogue-diff --add"
      mkdir -p "$nx_state"
      tmp=$(mktemp -p "$nx_state")
      awk -v row="$row" '{ print } !done && /^[[:space:]]*programs\.nixarchy\.apps = \{/ { print row; done = 1 }' \
        "$file" >"$tmp"
      nx_put "$tmp" "$file"
      echo "added $id's row from the current catalogue to $file"
    fi
  '';

  templateCategory =
    cat:
    let
      inCat = lib.filterAttrs (_: a: a.category == cat) available;
      rows = lib.concatStrings (lib.mapAttrsToList templateRow inCat);
    in
    lib.optionalString (inCat != { }) ''

        # ── ${cat} ${lib.concatStrings (lib.genList (_: "─") (60 - lib.stringLength cat))}
      ${rows}'';

  unavailableNote = lib.concatStrings (
    lib.mapAttrsToList (_: a: "#   ${a.label} — ${a.unavailable}\n") unavailable
  );

  # Every nixpkgs attribute the curated list already covers, mapped back to
  # its app id. nixarchy-pkg-add checks this first: typing `firefox` should
  # get you `nixarchy-app-enable firefox`, which sets programs.firefox and
  # brings policies and extensions with it, not a bare package in
  # systemPackages that does none of that. Both the app id and its attribute
  # are listed, because either is a plausible thing to type.
  # The newest stable release, for a machine on unstable asking for --stable:
  # unstable's oldest supported release is exactly that (2605 -> "26.05").
  stableRelease =
    let
      r = toString lib.trivial.oldestSupportedRelease;
    in
    "${builtins.substring 0 2 r}.${builtins.substring 2 2 r}";

  appAttrTable = pkgs.writeText "nixarchy-app-attrs.tsv" (
    lib.concatStrings (
      lib.mapAttrsToList (
        name: app:
        lib.concatMapStrings (key: "${key}\t${name}\n") (
          lib.unique ([ name ] ++ lib.optional (app ? attr) app.attr)
        )
      ) available
    )
  );

  # Why: docs/internals/modules/apps.md#the-curated-list-as-search-rows
  optionsJsonPath =
    let
      manual = config.system.build.manual.optionsJSON or null;
    in
    if manual == null then "" else "${manual}/share/doc/nixos/options.json";

  appIndexTable = pkgs.writeText "nixarchy-app-index.tsv" (
    lib.concatStrings (
      lib.mapAttrsToList (
        name: app:
        let
          flat = lib.replaceStrings [ "\n" "\t" ] [ " " " " ];
        in
        # The fifth field marks the rows `nixarchy try` can run: only an app
        # backed by a package attribute is runnable. A module app (firefox,
        # docker) has nothing to execute, so its preview must not sell a key
        # that would only print a refusal.
        "${name}\t${app.label}\t${app.category}\t${flat (app.note or "")}\t${
          if app ? attr then "try" else ""
        }\n"
      ) available
    )
  );

  # The catalogue from data/services.nix, as commented-out lines.
  #
  # Two shapes, because the catalogue has two kinds and the difference is the
  # whole point. A "bundled" entry writes the nixarchy option, because nixarchy
  # does something upstream does not. A "plain" entry writes the REAL upstream
  # line -- `services.flatpak.enable = true;` -- because there is nothing to
  # add, and a nixarchy alias for a one-line toggle would only be a second
  # vocabulary to unlearn the moment they read anyone else's configuration.
  serviceCatalogue = import ../data/services.nix;

  # Omarchy's language registry (#1289); `{}` on v4.0.4, which has none.
  languageRegistry = pkgs.writeText "nixarchy-languages.json" (
    let
      f = "${inputs.omarchy}/default/i18n/locales.json";
    in
    if builtins.pathExists f then builtins.readFile f else "{}"
  );

  # What only evaluation knows about keys sshd will read (#1611).
  sshFacts = pkgs.writeText "nixarchy-ssh-facts.json" (
    builtins.toJSON {
      declaredUsers = lib.attrNames (
        lib.filterAttrs (
          _: u: u.openssh.authorizedKeys.keys != [ ] || u.openssh.authorizedKeys.keyFiles != [ ]
        ) config.users.users
      );
      homeRead = config.services.openssh.authorizedKeysInHomedir;
      # Every entry is the user's own: nixpkgs adds its two only with sshd on
      # (sshd.nix:766,885), and the gate refuses that case before reading this.
      otherSources =
        lib.optional (
          config.services.openssh.authorizedKeysCommand != "none"
        ) config.services.openssh.authorizedKeysCommand
        ++ config.services.openssh.authorizedKeysFiles;
      sshdOn = config.services.openssh.enable;
    }
  );
  flatpakCatalogue = import ../data/flatpaks.nix;

  # Why: docs/internals/modules/apps.md#flatpaks-go-in-services-nix-rather-than-a-fourth-f
  flatpakIndexRows = pkgs.writeText "nixarchy-flatpak-rows.tsv" (
    lib.concatStrings (
      lib.mapAttrsToList (name: fp: ''
        flatpak	${name}	${fp.label} -- flatpak, from ${
          if fp ? remote then fp.remote.name else "Flathub"
        }		FLATPAK  ${name}\n\n${fp.label}\n${fp.note}\n\nDeclared, not reproducible: the id travels to your next machine, the version does not. Enabling this writes a line in your services selection:\n  programs.nixarchy.flatpaks.apps.${name}.enable = true;''\t
      '') flatpakCatalogue
    )
    # The way out of the catalogue. A row rather than a flag, because a flag
    # nobody knows about is not a search anyone finds -- and this is precisely
    # the row someone needs when the other three sources have failed them.
    # Escaped \n, not a real one: the preview field keeps its newlines escaped
    # like every other source, because the whole row must stay on ONE line. A
    # real newline splits this into five rows, four of them nonsense, and the
    # picker renders them without complaint.
    + "flatpak	flathub	Search all of Flathub for something not listed here (needs a network)		"
    + "SEARCH FLATHUB\\n\\nAsks flathub.org for anything, not just what nixarchy curates.\\n\\n"
    + "This is the only row here that needs a network, and the only one that can offer an app nobody has checked. A hit that is in nixarchy's catalogue is enabled the normal way; anything else prints a line for you to paste, because writing an unchecked app id into your configuration is not this tool's call to make.\t\n"
  );

  # The tier below the Flathub row: software in no repository at all (#581).
  # Same six-field shape, whole row on one line, preview newlines escaped --
  # the same rules the flathub row above documents. One static row, so
  # `nixarchy pkg new` is findable from the picker at all. Findable is the
  # honest word: the picker is a single fzf call, so this row appears only
  # when the query happens to match its own text -- a search for the missing
  # package's NAME matches nothing and closes the picker. The reliable
  # signpost is nixarchy-pkg-add's miss message, which names the command;
  # docs/manual/other-packages.md states the limitation.
  pkgNewIndexRow = pkgs.writeText "nixarchy-pkg-new-row.tsv" (
    "new	pkg-new	Missing from nixpkgs? Draft a new package from a source URL		"
    + "NOT IN NIXPKGS\\n\\nWhen nixpkgs, the app list and Flathub all miss, this drafts a derivation from the software's own source URL (e.g. a GitHub repo) with nix-init, builds it once, and keeps the draft either way.\\n\\nPicking this asks for the URL, then runs:\\n  nixarchy pkg new <url>\\n\\nNeeds a network. The result is a draft for you to review, not a finished package.\t\n"
  );

  flatpakRow =
    name: fp:
    let
      remote = lib.optionalString (fp ? remote) " — from ${fp.remote.name}, not Flathub";
    in
    "    # programs.nixarchy.flatpaks.apps.${name}.enable = true;  #@ ${name}"
    + "  # ${fp.note}${remote}\n";

  flatpakBlock = lib.optionalString (flatpakCatalogue != { }) (
    "    # ── Flatpak ──────────────────────────────────────\n"
    + "    #\n"
    + "    # Declared, not reproducible: the ids below travel to your next\n"
    + "    # machine, the versions do not. A rollback restores this list, not\n"
    + "    # the software that was installed from it, and the first switch\n"
    + "    # after enabling one needs a network.\n"
    + "    #\n"
    + "    # Their data in ~/.var/app is yours and nixarchy never touches\n"
    + "    # it: turning one off here removes the app, not what you did\n"
    + "    # with it.\n"
    + lib.concatStrings (lib.mapAttrsToList flatpakRow flatpakCatalogue)
    + "\n"
  );

  serviceRow =
    name: svc:
    let
      suffix = if svc ? note then "  # ${svc.note}" else "";
      line =
        if svc.kind == "bundled" then
          "programs.nixarchy.services.${name}.enable = true;"
        else
          "${lib.concatStringsSep "." svc.option}.${svc.optionAttr or "enable"} = true;";
    in
    "    # ${line}  #@ ${name}${suffix}\n";

  serviceCategories = lib.unique (map (s: s.category) (lib.attrValues serviceCatalogue));

  serviceCategoryBlock =
    category:
    let
      rows = lib.filterAttrs (_: s: s.category == category) serviceCatalogue;
      # A fixed rule rather than one padded to a column: the box-drawing
      # character is three bytes and fixedWidthString counts bytes, so the
      # arithmetic that looks right produces a negative width.
      header = "    # ── ${category} ──────────────────────────────────────\n";
    in
    header + lib.concatStrings (lib.mapAttrsToList serviceRow rows) + "\n";

  servicesTemplate = pkgs.writeText "nixarchy-services.nix" ''
    # Why: docs/internals/modules/apps.md#services-and-system-settings-as-nixos-configuratio
    { ... }:
    {
    ${lib.concatStrings (map serviceCategoryBlock serviceCategories)}${flatpakBlock}}
  '';

  # No catalogue, on purpose.
  advancedTemplate = pkgs.writeText "nixarchy-advanced.nix" ''
    # Why: docs/internals/modules/apps.md#anything-at-all
    { ... }:
    {
    }
  '';

  appsTemplate = pkgs.writeText "nixarchy-apps.nix" ''
    # Why: docs/internals/modules/apps.md#applications-available-through-the-omarchy-menu-as
    { ... }:
    {
      programs.nixarchy.apps = {
    ${lib.concatStrings (map templateCategory categories)}  };
    }

    # Offered by the Omarchy menu but with no nixpkgs equivalent:
    ${unavailableNote}'';

  # Activates a system, and goes back unless somebody confirms it in time (#2513).
  confirm = lib.getExe (pkgs.callPackage ../pkgs/nixarchy-confirm.nix { });

  homeTemplate = pkgs.writeText "nixarchy-home.nix" ''
    { pkgs, pkgsOther, ... }:
    {
      home.packages = with pkgs; [  #@pkgs-begin
      ];  #@pkgs-end
    }
  '';

  homeAppsTemplateText = ''
    # Generated by nixarchy-apply. Do not edit -- your files
    # are ~/.config/nixarchy/{apps,services,advanced,flatsnap,home}.nix and
    # this is regenerated from them on every apply.
    { config, options, lib, ... }:
    let
      configuredElsewhere = lib.any (d: d.file != __curPos.file && d.value ? "@USER@")
        options.home-manager.users.definitionsWithLocations;
    in
    {
      imports = [@IMPORTS@ ];
      home-manager.users."@USER@".imports = [
        { _module.args.pkgsOther = if config.programs.nixarchy.otherChannel.flake != null
            then config._module.args.pkgsOther else null; }
        ./nixarchy/home.nix
      ];
      assertions = [
        { assertion = config.home-manager.useGlobalPkgs; message = "nixarchy: home.nix needs home-manager.useGlobalPkgs = true"; }
        { assertion = config.users.users."@USER@".isNormalUser or false; message = "nixarchy: @USER@ is not a normal user on this machine"; }
        { assertion = configuredElsewhere; message = "nixarchy: @USER@ has no Home Manager configuration of their own; home.nix adds to one, it does not create one"; }
      ];
    }
  '';
  homeAppsTemplate = pkgs.writeText "nixarchy-home-apps-template.nix" homeAppsTemplateText;

  # summon would run upstream's action otherwise (omacom/omarchy#15742)
  devenvRow = lang: {
    disabled = "true";
    action = "true";
    description = "Not available on NixOS — use `languages.${lang}` in a project's devenv.nix";
  };
  # Why: docs/internals/modules/apps.md#the-menu-defaults
  overrideSpec = pkgs.writeText "nixarchy-menu-overrides.json" (
    builtins.toJSON (
      {
        "install.package" = {
          # Upstream wears the Arch logo here; the generator would carry it
          # across untouched, since it only fills in what an override omits.
          icon = "󰉉";
          label = "Edit app selection";
          action = "omarchy-launch-editor $HOME/.config/nixarchy/apps.nix";
          description = "Every Omarchy app, as NixOS options";
        };
        # A new row, not an override: upstream has no equivalent because on
        # Arch there is nothing to search that pacman does not already answer.
        # The generator accepts an id upstream does not ship as long as the
        # override names the row itself, which is why label and icon are here.
        "install.search" = {
          icon = "󰍉";
          label = "Search";
          action = "omarchy-launch-floating-terminal-with-presentation nixarchy-search";
          description = "Every package, NixOS option and Omarchy app, in one picker";
        };
        # Nixarchy's own folder (#1412): the panels and Nixi nixarchy ships,
        # after Trigger, so they stop reading as Omarchy's. A new root with no
        # action, like setup.secret; every child names it with `parent`.
        # Always emitted: "help" below is unconditional, so a folder emitted
        # "only when a child is" is this same row. The children's `when`
        # guards hide it at runtime like any parent.
        "nixarchy" = {
          icon = "󱄅";
          label = "Nixarchy";
          description = "Nixarchy's own panels and Nixi";
        };
        # The panel that ships on by default (#766). The helper, never a bare
        # `omarchy-shell shell toggle`: toggling a plugin that is off exits 0
        # and does nothing, and `when` hides the row once it is turned off.
        # Nixi's chat panel (#961). The id is "help" DELIBERATELY: nixi's
        # install.py writes a row under exactly that id into the user's
        # ~/.config/omarchy/extensions/omarchy-menu.jsonc, and that file
        # overrides this one by id. Sharing the id is what makes two Nixi rows
        # unreachable -- rename this to setup.nixi and every machine that ran
        # nixi's installer gets both.
        #
        # `action` is a bare command, not a floating terminal, unlike the
        # trigger.ask rows. The assertion in pkgs/omarchy/default.nix covers
        # trigger.ask* and setup.local-ai only; this row is the counter-example
        # if that is ever widened.
        "help" = {
          parent = "nixarchy";
          icon = "󰙴";
          label = "Nixi";
          aliases = [
            "help"
            "how"
            "ask"
            "nixi"
          ];
          action = "nixi";
          # `command -v nixi`, NOT `nixarchy-plugin --enabled <id>`. nixi is
          # installed by services.nixi.enable (modules/home.nix), a module from
          # nixi's own flake -- it is not in programs.nixarchy.plugins, so
          # nixarchy-plugin does not know that id and checks.menu-verbs refuses
          # the row. Same shape as the antigravity agent row, which guards on
          # `command -v agy`: the row runs `nixi`, so the question is whether
          # `nixi` is there.
          when = "command -v nixi >/dev/null";
          description = "Ask Nixi anything about this machine";
        };

        "install.packages" = {
          icon = "󰏖";
          label = "Packages";
          action = "nixarchy-plugin nixarchy.pkg";
          when = "nixarchy-plugin --enabled nixarchy.pkg";
          description = "Browse, add and apply packages in a panel";
        };

        # Flatpak & Snap (#912). Same shape as install.packages: the helper, and
        # `when` hides the row once the plugin is turned off. nixarchy is the
        # row's only source: the plugin dropped its own extraEntries copy
        # (olafkfreund/nixarchy-flatsnap#4).
        "install.flatsnap" = {
          icon = "󰏗";
          label = "Flatpak & Snap";
          action = "nixarchy-plugin nixarchy.flatsnap";
          when = "nixarchy-plugin --enabled nixarchy.flatsnap";
          description = "Paste a Flathub or Snapcraft link and install it declaratively";
        };

        # The GitLab pipelines panel (#770). nixarchy declares these rows and
        # its copy carries `menu.managed`, so the panel does not also write
        # them into the user's menu extension file.
        "trigger.gitlab-pipelines" = {
          parent = "nixarchy";
          icon = "";
          label = "GitLab Pipelines";
          action = "nixarchy-plugin olafkfreund.gitlab-pipelines";
          when = "nixarchy-plugin --enabled olafkfreund.gitlab-pipelines";
          aliases = [
            "gitlab"
            "pipelines"
            "ci"
          ];
          description = "Project pipelines, stages and jobs · Super+Alt+P";
        };
        "learn.gitlab-pipelines-keybindings" = {
          icon = "";
          label = "GitLab Pipelines keybindings";
          action = "python3 $HOME/.config/omarchy/plugins/olafkfreund.gitlab-pipelines/menu.py keys";
          when = "nixarchy-plugin --enabled olafkfreund.gitlab-pipelines";
          description = "All pipeline panel controls · Super+Ctrl+Alt+P";
        };

        # The GitHub Actions panel (#772), the same way.
        "trigger.github-actions" = {
          parent = "nixarchy";
          icon = "";
          label = "GitHub Actions";
          action = "nixarchy-plugin olafkfreund.github-actions";
          when = "nixarchy-plugin --enabled olafkfreund.github-actions";
          aliases = [
            "github"
            "actions"
            "workflows"
          ];
          description = "Repository workflow runs, jobs and steps · Super+Alt+A";
        };
        "learn.github-actions-keybindings" = {
          icon = "";
          label = "GitHub Actions keybindings";
          action = "python3 $HOME/.config/omarchy/plugins/olafkfreund.github-actions/menu.py keys";
          when = "nixarchy-plugin --enabled olafkfreund.github-actions";
          description = "All workflow panel controls · Super+Ctrl+Alt+A";
        };

        # The herdr sessions widget (#771): its sessions in the bar, and the
        # sheet of keys that only exist while its menu has the keyboard.
        "trigger.herdr" = {
          parent = "nixarchy";
          icon = "";
          label = "Herdr";
          action = "nixarchy-plugin nixarchy.herdr";
          when = "nixarchy-plugin --enabled nixarchy.herdr";
          aliases = [
            "herdr"
            "sessions"
            "agents"
          ];
          description = "Your herdr sessions and their agents · Super+Alt+H";
        };
        "learn.herdr-keybindings" = {
          icon = "";
          label = "Herdr keybindings";
          action = "$HOME/.config/omarchy/plugins/nixarchy.herdr/bin/herdr-menu-keys";
          when = "nixarchy-plugin --enabled nixarchy.herdr";
          description = "The keys of the herdr sessions menu";
        };

        # Opens the bar's weather popup, where the place is picked: upstream's own
        # `omarchy-notification-weather` reaches it the same way. Needs the weather
        # widget on the bar: without it the shell answers "unknown" (exit 0), and the
        # row falls back to the command, which prints the place and its usage.
        "setup.location" = {
          icon = "󰍎";
          label = "Location";
          action = "out=$(omarchy-shell shell summon omarchy.weather) && [ \"$out\" != unknown ] || omarchy-launch-floating-terminal-with-presentation nixarchy-location";
          description = "Where the weather and Nixi think you are";
          aliases = [
            "weather"
            "city"
            "where"
          ];
        };

        # The Secrets group (#611). A new parent with no action of its own,
        # which is legitimate for a submenu -- Menu.qml renders the children.
        # Every row here is a new id upstream does not ship, so every one of
        # them carries its own `label` and `icon`: the generator fails on a
        # row it cannot name, and a row that omits `label` renders the raw id
        # rather than inheriting one.
        #
        # `secret new` and not `secret add`: tests/menu-verbs.nix checks each
        # of these actions against the verbs nixarchy-secret's own case block
        # accepts, because the last row written to match a menu KEY rather
        # than a CLI shipped broken and was found by a tester.
        "setup.secret" = {
          icon = "󰌾";
          label = "Secrets";
          aliases = [
            "password"
            "key"
            "token"
            "sops"
            "credential"
          ];
        };
        "setup.secret.new" = {
          icon = "󰷖";
          label = "New secret";
          action = "omarchy-launch-floating-terminal-with-presentation nixarchy-secret new";
          description = "A password or key a service on this machine can read. Encrypted to this machine";
        };
        "setup.secret.copy" = {
          icon = "󰅍";
          label = "Copy a secret";
          action = "omarchy-launch-floating-terminal-with-presentation nixarchy-secret copy";
          description = "Put one on the clipboard. Never written to disk";
        };
        "setup.secret.list" = {
          icon = "󰈙";
          label = "What secrets exist";
          action = "omarchy-launch-floating-terminal-with-presentation nixarchy-secret list";
          description = "Everything this machine declares, and what reads each one";
        };
        "setup.secret.edit" = {
          icon = "󰏫";
          label = "Edit secrets";
          action = "omarchy-launch-floating-terminal-with-presentation nixarchy-secret edit";
          description = "Open the encrypted store in your editor";
        };

        # Why: docs/internals/modules/apps.md#backup-and-recovery-one-menu-542
        "system.recovery" = {
          icon = "󰁯";
          label = "Backup and recovery";
          aliases = [
            "recovery"
            "restore"
            "backup"
          ];
        };

        # Restores before backups, in source order: #542 wants an emergency
        # read left-to-right as "what to try first", and Menu.qml lists a
        # parent's children in the order this file declares their ids in.
        "system.recovery.rollback" = {
          icon = "󰕍";
          label = "Roll back";
          aliases = [ "rollback" ];
          action = "omarchy-launch-floating-terminal-with-presentation nixarchy-rollback";
          description = "Switch to an earlier system generation. Your home directory is not touched";
        };

        # Why: docs/internals/modules/apps.md#the-off-disk-half-beside-the-on-disk-one
        "system.recovery.home-backup.restore" = {
          icon = "󰇚";
          label = "Restore desktop config";
          parent = "system.recovery";
          when = "nixarchy-home-backup --check";
          action = "omarchy-launch-floating-terminal-with-presentation nixarchy-home-backup restore";
          description = "Copy your bar, keybindings and themes back out of the backup. Works on a new machine";
        };

        "system.recovery.home-backup" = {
          icon = "󰁯";
          label = "Back up desktop config";
          when = "nixarchy-home-backup --check";
          action = "omarchy-launch-floating-terminal-with-presentation nixarchy-home-backup";
          description = "Push your bar, keybindings and themes to a private git repository. Survives the disk";
        };

        # Why: docs/internals/modules/apps.md#beside-roll-back-because-they-are-the-two-halves-o
        "system.recovery.backup" = {
          icon = "󰆔";
          label = "Back up configuration";
          when = "test -e /etc/nixarchy/managed";
          action = "omarchy-launch-floating-terminal-with-presentation nixarchy-config-repo";
          description = "Commit and push this machine's NixOS configuration, so a reinstall can bring it back";
        };

        # Deliberately not called "backup" -- #478 names the trap: someone
        # loses a disk, boots the "backup", and gets a clean machine with
        # none of their files. The image reinstalls the SYSTEM; files come
        # back from the rows above.
        "system.recovery.reinstall-iso" = {
          icon = "󰗮";
          label = "Build reinstall image";
          when = "nixarchy-reinstall-iso --check";
          action = "omarchy-launch-floating-terminal-with-presentation nixarchy-reinstall-iso";
          description = "A bootable image that reinstalls this machine's system on new hardware. Not a backup: it carries none of your files";
        };

        "install.aur" = {
          when = "false";
        };

        # Upstream wears the Arch logo here and runs `pacman -Rns` on the
        # selection. This picks over the app selection instead, and only ever
        # edits ~/.config/nixarchy/apps.nix -- never the user's own NixOS
        # configuration, which nixarchy does not own. One picker for all
        # three kinds the Install picker writes -- apps, extra packages,
        # options -- so Remove covers what Install can add (#494, #522).
        "remove.package" = {
          icon = "󰭌";
          label = "App / package";
          action = "omarchy-launch-floating-terminal-with-presentation nixarchy-app-remove";
          description = "Deselect apps, added packages and options, then Apply changes to rebuild without them";
        };

        # Upstream's label is "Omarchy" and its action pulls a git checkout and
        # runs pacman. The action is already replaced (see pkgs/omarchy/nix-bin);
        # this is the label catching up with what it now does.
        "update.omarchy" = {
          icon = "󰭌";
          label = "Nixarchy";
          description = "nh os switch --update: move every flake input forward, then rebuild";
        };

        # Two separate choices, in two groups (#529, #1278).
        #
        # `update.channel` is WHICH OMARCHY you run: the release branch, the
        # edge branch, or a checkout of your own. Upstream's four rows are a
        # pacman repository choice; here they edit `nixarchy.url` in the user's
        # flake through `nixarchy-channel omarchy`. Their check marks come from
        # upstream's `omarchy-channel-current`, which now delegates to the same
        # command. `rc` stays hidden: it has no meaning here, and a row that
        # does something other than its name is the failure this menu guards
        # against most.
        #
        # `update.nixpkgs` is WHICH NIXPKGS: stable or unstable, with
        # home-manager moving as its pair. It is the old Channel group, kept
        # because it is a real choice, and it touches different lines of the
        # flake, so the two never edit each other. The user's rule from
        # nixarchy-unfreeze applies to both: only lines this project wrote are
        # rewritten, and a reshaped flake gets the edit printed instead.
        "update.channel" = {
          icon = "󰓾";
          label = "Channel";
          description = "Which Omarchy you run: stable, edge, or your own checkout. Separate from nixpkgs";
        };
        "update.channel.stable" = {
          icon = "🟢";
          label = "Stable";
          action = "omarchy-launch-floating-terminal-with-presentation nixarchy-channel omarchy stable";
          description = "The release branch: what has been through a release";
        };
        "update.channel.edge" = {
          icon = "🟠";
          label = "Edge";
          action = "omarchy-launch-floating-terminal-with-presentation nixarchy-channel omarchy edge";
          description = "Omarchy's quattro branch, published when its checks pass. Newer, less settled";
        };
        "update.channel.dev" = {
          icon = "🔴";
          label = "Dev";
          action = "omarchy-launch-floating-terminal-with-presentation nixarchy-channel omarchy dev";
          description = "Edge, with Omarchy taken from your checkout in ~/omarchy. Only committed changes are built";
        };
        "update.channel.rc" = {
          when = "false";
        };
        "update.nixpkgs" = {
          icon = "󰏖";
          label = "Nixpkgs";
          description = "Follow stable or unstable nixpkgs. Nixarchy is developed against unstable";
        };
        "update.nixpkgs.stable" = {
          icon = "󰋼";
          label = "Stable";
          action = "omarchy-launch-floating-terminal-with-presentation nixarchy-channel stable";
          description = "nixos-26.05 and the matching home-manager. Less tested here, not more";
          checked = "[[ \"$(nixarchy-channel --current)\" == stable ]]";
        };
        "update.nixpkgs.unstable" = {
          icon = "󰇾";
          label = "Unstable";
          action = "omarchy-launch-floating-terminal-with-presentation nixarchy-channel unstable";
          description = "nixos-unstable, what nixarchy is developed and tested against";
          checked = "[[ \"$(nixarchy-channel --current)\" == unstable ]]";
        };

        # quattro's Ollama rows (#1278). Ollama here is services.ollama under
        # programs.nixarchy.localAi, so Install opens Local AI, and upstream's
        # Uninstall -- `sudo systemctl disable --now ollama.service` -- is
        # hidden: on NixOS that lasts only until the next switch.
        "install.ai.ollama" = {
          action = "omarchy-launch-floating-terminal-with-presentation nixarchy-local-ai";
          description = "Set up a local model through programs.nixarchy.localAi";
        };
        "remove.ai.ollama" = {
          when = "false";
        };
        # quattro's passwordless-sudo toggle writes /etc/sudoers.d and
        # /etc/tmpfiles.d rules; on NixOS sudo is configuration (#1280).
        "setup.security.passwordless-sudo" = {
          when = "false";
        };
        "setup.security.passwordless-login" = {
          ifUpstream = true;
          when = "false";
        };
        # The Arch wiki is the wrong manual on a NixOS host. All three wear
        # nf-linux-nixos (U+F1105), the snowflake -- the icon and label are
        # stated explicitly because the generator only carries upstream's
        # across when an override does not bring its own.
        "learn.arch" = {
          icon = "󱄅";
          label = "NixOS";
          action = "omarchy-launch-webapp 'https://wiki.nixos.org/'";
          description = "NixOS Wiki";
        };
        "learn.nixpkgs" = {
          icon = "󱄅";
          label = "Nixpkgs";
          action = "omarchy-launch-webapp 'https://search.nixos.org/packages'";
          description = "Search for a package";
        };
        "learn.nix-options" = {
          icon = "󱄅";
          label = "NixOS Options";
          action = "omarchy-launch-webapp 'https://search.nixos.org/options'";
          description = "Search NixOS configuration options";
        };
        # Beside Apply, because it answers the question Apply raises: what
        # does this change look like, before the machine switches to it?
        # NOT "nixarchy vm" -- that name is taken by MicroVM sandboxes, and
        # docs/manual/sandboxes.md says outright "Not nixarchy's own test
        # VM". #485 settles the name.
        "install.preview" = {
          icon = "󰍹";
          label = "Preview changes";
          action = "omarchy-launch-floating-terminal-with-presentation nixarchy-preview";
          description = "Build this configuration and boot it in a VM window, before switching the machine to it";
        };
        "install.apply" = {
          icon = "";
          label = "Apply changes";
          action = "nixarchy-plugin nixarchy.rebuild";
          description = "Copy the selection into your flake and nixos-rebuild switch";
        };
        # Add Plugin opens the Plugin Browser (#913): browse the marketplace and
        # audit a plugin before it is installed. Upstream's Git-URL prompt stays,
        # one row down, for a URL you already have. `when` hides this row once
        # the panel is turned off; the URL row stays.
        "setup.plugin.add" = {
          icon = "󰖟";
          label = "Add Plugin";
          action = "nixarchy-plugin io.github.olafkfreund.nixarchy-plugin-browser";
          when = "nixarchy-plugin --enabled io.github.olafkfreund.nixarchy-plugin-browser";
          aliases = [
            "marketplace"
            "plugin browser"
            "install plugin"
          ];
          description = "Search the plugin marketplace; audit before installing · Super+Alt+U";
        };
        "setup.plugin.add-url" = {
          icon = "󰌷";
          label = "Add Plugin from URL";
          action = "omarchy-launch-floating-terminal-with-presentation 'omarchy-plugin-add'";
          description = "Install a plugin from its Git URL, without the audit";
        };
      }
      // lib.optionalAttrs (!isEdge) {
        # The tag still has Direct Boot; hide its Arch bootloader action.
        "setup.direct-boot".when = "false";
      }
      # With nixarchy-voice on, omarchy-voice is its program, which has no effect or voice
      # subcommand (#2200). Hidden rows still run `checked`, and `menu summon` runs an action.
      //
        lib.optionalAttrs
          (cfg.user != null && (config.home-manager.users.${cfg.user}.programs.omarchy-voice.enable or false))
          (
            lib.genAttrs [ "appearance.voice-effect" "setup.default.voice" ] (_: {
              ifUpstream = true;
              when = "false";
            })
            //
              lib.genAttrs
                [
                  "appearance.voice-effect.halo"
                  "appearance.voice-effect.ribbons"
                  "setup.default.voice.man"
                  "setup.default.voice.woman"
                ]
                (_: {
                  ifUpstream = true;
                  when = "false";
                  checked = "false";
                  action = "true";
                })
          )
      // lib.optionalAttrs isEdge {
        "install.gaming.tools" = {
          ifUpstream = true;
          disabled = "true";
          action = "true";
          description = "Declare MangoHud and Gamescope as packages, and enable programs.gamemode in your NixOS configuration";
        };
      }
      //
        lib.mapAttrs
          (_: description: {
            ifUpstream = true;
            disabled = "true";
            action = "true";
            inherit description;
          })
          {
            "setup.region.edition.global" = "The Arch mirror and provisioning switch is unavailable on NixOS";
            "setup.region.edition.cn" = "The Arch mirror and provisioning switch is unavailable on NixOS";
            "install.style.font.maple" =
              "Declare your chosen Maple Mono CN font in fonts.packages in your NixOS configuration";
            # The same row where 237a63e moved it.
            "appearance.font.install.maple" =
              "Declare your chosen Maple Mono CN font in fonts.packages in your NixOS configuration";
            "update.process.browser" = "Browser prewarming is disabled on NixOS";
          }
      // lib.optionalAttrs devenvEnabled {
        # The Dev environments panel (#802). The helper rather than a bare
        # toggle, as install.packages: an off plugin is named, not toggled,
        # and `when` hides the row once it is turned off.
        "trigger.devenv" = {
          parent = "nixarchy";
          icon = "󱄅";
          label = "Dev environments";
          action = "nixarchy-plugin nixarchy.devenv";
          when = "nixarchy-plugin --enabled nixarchy.devenv";
          aliases = [
            "devenv"
            "environments"
            "projects"
            "dev shell"
          ];
          description = "List, create, enter and manage devenv projects · Super+Alt+E";
        };
      }
      // lib.optionalAttrs podmanEnabled {
        # The helper, as install.packages: an off plugin is named, not toggled.
        # No `docker` alias, unlike the plugin's own snippet: where the engine is
        # Docker, searching "docker" must not open a podman panel.
        "trigger.podman" = {
          parent = "nixarchy";
          icon = "";
          label = "Podman";
          action = "nixarchy-plugin nixarchy.podman";
          when = "nixarchy-plugin --enabled nixarchy.podman";
          description = "Containers, images, volumes and networks in a panel";
          aliases = [
            "podman"
            "containers"
            "images"
            "volumes"
            "networks"
          ];
        };
      }
      // lib.optionalAttrs boxesEnabled {
        # The Boxes group is the Distrobox panel now (#766 PR D): it enters,
        # removes and creates -- from nixarchy's own templates, which boxes.nix
        # writes where the panel reads them. The `box` alias stays: it is how
        # somebody who knew the retired `nixarchy box` finds the panel (#801).
        "trigger.box" = {
          parent = "nixarchy";
          icon = "󰆧";
          label = "Boxes";
          aliases = [
            "box"
            "distrobox"
          ];
          action = "nixarchy-plugin nixarchy.distrobox";
          when = "nixarchy-plugin --enabled nixarchy.distrobox";
          description = "Your boxes, and new ones from a template · Super+Alt+D";
        };
      }
      // lib.optionalAttrs cfg.enable {
        # Why: docs/internals/modules/apps.md#the-sandboxes-group-226
        # The panel is the Sandbox group now (#766): its five child rows are
        # gone -- each called a verb with no name, so none could succeed (#781).
        "trigger.vm" = {
          parent = "nixarchy";
          icon = "󰦛";
          label = "Sandbox";
          aliases = [
            "vm"
            "sandbox"
            "microvm"
          ];
          action = "nixarchy-plugin nixarchy.microvm";
          when = "nixarchy-vm --check && nixarchy-plugin --enabled nixarchy.microvm";
          description = "Disposable and permanent VMs in a panel · Super+Alt+V";
        };
        # With the panel turned off, the terminal is still a way in.
        "trigger.vm-list" = {
          parent = "nixarchy";
          icon = "󰆓";
          label = "Sandbox";
          action = "omarchy-launch-floating-terminal-with-presentation nixarchy-vm list";
          when = "nixarchy-vm --check && ! nixarchy-plugin --enabled nixarchy.microvm";
          description = "The panel is off: what you have created, in a terminal";
        };
        # #1304: hidden. There is nothing to remove: upstream's arm was `elixir|phoenix`.
        "remove.development.elixir.phoenix".when = "false";
        "install.development.rails" = devenvRow "ruby";
        "install.development.php.laravel" = devenvRow "php";
        "install.development.elixir.phoenix" = devenvRow "elixir";
        "remove.development.rails" = devenvRow "ruby" // {
          when = "true";
        };
        "remove.development.php.laravel" = devenvRow "php" // {
          when = "true";
        };
        # #1304: omarchy-dns now explains instead of switching, and these
        # three ran with no terminal to show it in.
        "setup.network.dns.dhcp".action =
          "omarchy-launch-floating-terminal-with-presentation 'omarchy-dns DHCP'";
        "setup.network.dns.cloudflare".action =
          "omarchy-launch-floating-terminal-with-presentation 'omarchy-dns Cloudflare'";
        "setup.network.dns.google".action =
          "omarchy-launch-floating-terminal-with-presentation 'omarchy-dns Google'";
        # #1304: plain bash, so #1301's rule for pkg-guarded rows leaves these alone.
        "remove.security.fingerprint".when = "command -v fprintd-enroll >/dev/null";
        "remove.security.fido2".when = "[[ -e /etc/fido2 ]]";
        # #1320: dimmed with a reason. `true` because `omarchy menu summon <id>`
        # runs a row's action whatever its when or disabled says (omacom/omarchy#15742).
        "install.windows" = {
          disabled = "true";
          action = "true";
          description = "Not available on NixOS — Omarchy's Windows VM needs rooted Docker and an FHS PATH. Use programs.virt-manager in your configuration";
        };
        "trigger.hardware.hybrid-gpu-on" = {
          disabled = "true";
          action = "true";
          description = "Not available on NixOS — Omarchy's switch writes /usr/lib/systemd/system-sleep. Use services.supergfxd in your configuration";
        };
        "trigger.hardware.hybrid-gpu-off" = {
          disabled = "true";
          action = "true";
          description = "Not available on NixOS — Omarchy's switch writes /usr/lib/systemd/system-sleep. Use services.supergfxd in your configuration";
        };
        "install.ai.hermes" = {
          disabled = "true";
          action = "true";
          description = "Not available on NixOS — Hermes installs itself under /usr/share/hermes-desktop, and nixpkgs has no package";
        };
        "install.ai.perplexity" = {
          disabled = "true";
          action = "true";
          description = "Not available on NixOS — a pacman package nixpkgs does not carry";
        };
        # #1320: hidden, since nothing can be installed to remove; `true` for the same reason.
        "remove.windows" = {
          when = "false";
          action = "true";
        };
        "remove.ai.hermes" = {
          when = "false";
          action = "true";
        };
        "remove.ai.perplexity" = {
          when = "false";
          action = "true";
        };
        "remove.browser.brave-origin" = {
          when = "false";
          action = "true";
        };
        # #1304: the routes nixarchy already has.
        "install.gaming.geforce-now" = {
          action = "nixarchy-service-enable geforce-now";
          description = "Flatpak — declared in your configuration, but updated by Flathub rather than by a rebuild";
        };
        "install.ai.ollama" = {
          action = "omarchy-launch-floating-terminal-with-presentation nixarchy-local-ai";
          description = "Ollama is programs.nixarchy.localAi here: set it up in a terminal";
        };
      }
      # #1304: the catalogue's openssh route, in its rows' shape. Setup dims
      # rather than hides: a negated grep on a missing services.nix is true.
      # Quattro d10a208 moved both rows under setup.security.ssh (#2184).
      // (
        let
          # Not lib.hasInfix: its regex overflows CI's nix on a 100 KB file (#2281).
          menu = builtins.readFile "${inputs.omarchy}/default/omarchy/omarchy-menu.jsonc";
          moved = lib.replaceStrings [ ''"setup.security.ssh.sshd"'' ] [ "" ] menu != menu;
          enabled = "grep -qE '^[[:space:]]*[^#[:space:]].*#@ openssh([[:space:]]|$)' $HOME/.config/nixarchy/services.nix";
        in
        {
          ${if moved then "setup.security.ssh.sshd" else "setup.security.sshd"} = {
            action = "omarchy-launch-floating-terminal-with-presentation 'nixarchy-service-enable openssh'";
            disabled = enabled;
            description = "Add your key and turn on SSH with passwords off, then Apply changes";
          };
          ${if moved then "setup.security.ssh.stop-logins" else "remove.security.sshd"} = {
            action = "nixarchy-service-disable openssh";
            when = enabled;
            description = "Remove from your services, then Apply changes";
          };
        }
        # Both need ssh-tpm-agent, which the declined migration 1796630073 would install.
        // lib.optionalAttrs moved {
          # `true` too: summoning a row by id runs its action whatever `when` says.
          "setup.security.ssh.publish" = {
            when = "false";
            action = "true";
          };
          "setup.security.ssh.switch" = {
            when = "false";
            action = "true";
          };
        }
      )
      # Snapshots need the `home` snapper config omarchy-snapshot drives;
      # only the installer sets one, so Mode A gets no rows that only refuse (#1303).
      // lib.optionalAttrs (cfg.enable && !isEdge) {
        # Upstream removed Direct Boot on edge; the tag still needs its unsafe action dimmed.
        "setup.direct-boot" = {
          when = "true";
          disabled = "true";
          action = "true";
          description = "Not available on NixOS — needs efibootmgr and an Omarchy UKI. NixOS writes its own boot entries on every rebuild";
        };
      }
      // lib.optionalAttrs (config.services.snapper.configs ? home) {
        # Explicit `parent`: MenuModel.js's default parent for this id is
        # "system.recovery.snapshot" (its own id with the last segment
        # dropped) -- the PEER row below, not this menu. Left to the
        # default, this row would render one level too deep: invisible when
        # browsing System > Backup and recovery, reachable only by search --
        # the same trap trigger.snapshot.restore was already in under
        # Trigger, and the reason system.recovery.home-backup.restore above
        # needs the same override.
        "system.recovery.snapshot.restore" = {
          icon = "󰦛";
          label = "Restore from snapshot";
          parent = "system.recovery";
          action = "omarchy-launch-floating-terminal-with-presentation omarchy-snapshot restore";
          description = "Open an earlier version of your home directory and copy back what you want";
        };

        # Upstream's snapshots are taken by its updater and restored from
        # the boot menu, and neither happens here. This is a new row, so it
        # carries its own label and icon.
        "system.recovery.snapshot" = {
          icon = "󰆓";
          label = "Snapshot home";
          action = "omarchy-launch-floating-terminal-with-presentation omarchy-snapshot create";
          description = "Save your home directory as it is now. Instant, and costs nothing until files change";
        };
      }
      # Why: docs/internals/modules/home.md#the-default-plugins-are-on-from-the-first-login
      //
        lib.optionalAttrs
          (
            cfg.enable
            && (
              if cfg.user != null then
                config.home-manager.users.${cfg.user}.programs.nixarchy.defaultPlugins.menu or true
              else
                true
            )
          )
          {
            # Run directly, as upstream's setup.default.agent.* rows do; nothing
            # here writes shell.json (#847), the shell's own verbs do.
            "setup.default.menu" = {
              icon = "󰍜";
              label = "Menu";
              title = "Default Menu";
              description = "Omarchy's own menu, or nixarchy's Raycast-style one";
            };
            "setup.default.menu.omarchy" = {
              # Omarchy's own glyph, from its icon font, as Update ▸ Omarchy wears.
              icon = "";
              iconFont = "omarchy";
              label = "Omarchy";
              action = "omarchy-plugin-disable nixarchy.menu";
              checked = "! nixarchy-plugin --enabled nixarchy.menu";
              description = "Use Omarchy's own menu";
            };
            "setup.default.menu.nixarchy" = {
              icon = "󱄅";
              label = "Nixarchy";
              # The marker is the hook's own record (modules/home.nix): without it,
              # removing nixarchy-menu later (defaultPlugins.menu = false) never
              # restores omarchy.menu, and the machine has no menu at all.
              action = "omarchy-plugin-enable nixarchy.menu && s=\${XDG_STATE_HOME:-$HOME/.local/state}/nixarchy/enabled-once && mkdir -p \"$s\" && echo omarchy.menu > \"$s/nixarchy.menu\"";
              checked = "nixarchy-plugin --enabled nixarchy.menu";
              description = "Use nixarchy-menu, which replaces Omarchy's";
            };
          }
      //
        lib.mapAttrs'
          (
            name: app:
            lib.nameValuePair (menuIdOf app) (
              # An edge-only row an older edge pin (a fallback build) may not ship yet: drop it there (#1896).
              lib.optionalAttrs ((app.edge or null) == "only") { ifUpstream = true; }
              // (
                if app ? unavailable then
                  {
                    disabled = "true";
                    # summon would run upstream's action otherwise (omacom/omarchy#15742)
                    action = "true";
                    description = "Not available on NixOS — ${app.unavailable}";
                  }
                else
                  {
                    action = "nixarchy-app-enable ${name}";
                    # Why: docs/internals/modules/apps.md#dim-when-the-app-is-in-the-selection-or-already-on
                    disabled =
                      "grep -qE '^[[:space:]]*${name}\\.enable' $HOME/.config/nixarchy/apps.nix"
                      + " || command -v ${appBinary name app} >/dev/null 2>&1";
                    description = "Enable in ~/.config/nixarchy/apps.nix, then Apply changes";
                  }
              )
            )
          )
          (
            # A row marked edge = "only"/"absent" names a menu row only one pin has (#1752).
            lib.filterAttrs (_: a: a ? menuId && (a.edge or null) != (if isEdge then "absent" else "only")) apps
          )
      # Why: docs/internals/modules/apps.md#the-services-catalogue-as-menu-rows
      // lib.mapAttrs' (
        name: fp:
        lib.nameValuePair "install.flatpak.${name}" {
          icon = "󰏓";
          inherit (fp) label;
          action = "nixarchy-service-enable ${name}";
          disabled = "grep -qE '^[[:space:]]*[^#[:space:]].*#@ ${name}([[:space:]]|$)' $HOME/.config/nixarchy/services.nix";
          description = "Flatpak — declared in your configuration, but updated by Flathub rather than by a rebuild";
        }
      ) flatpakCatalogue
      # The Flatpak rows' parent: without it every one is an orphan,
      # reachable only by search (#1302).
      // lib.optionalAttrs (flatpakCatalogue != { }) {
        "install.flatpak" = {
          icon = "󰏓";
          label = "Flatpak";
        };
      }
      // lib.mapAttrs' (
        name: svc:
        lib.nameValuePair (svc.menuId or "install.service.${name}") {
          icon = svc.icon or "󰒓";
          inherit (svc) label;
          action =
            if svc.terminal or false then
              "omarchy-launch-floating-terminal-with-presentation 'nixarchy-service-enable ${name}'"
            else
              "nixarchy-service-enable ${name}";
          # Dim when the marked line is live, which is the same question
          # nixarchy-service-enable asks. Not the app rows' test: a plain
          # entry's line begins with services.flatpak, not with the id, so
          # matching on the id would never fire.
          disabled = "grep -qE '^[[:space:]]*[^#[:space:]].*#@ ${name}([[:space:]]|$)' $HOME/.config/nixarchy/services.nix";
          description = svc.note;
        }
      ) serviceCatalogue
      // cfg.menu.extraEntries
    )
  );

  # arch package name -> our app id. The generator uses this to find upstream's
  # remove.* rows, which identify their app by `omarchy-pkg-present <arch>` in
  # their `when`, and rewrite them to disable the app in the selection instead.
  archMap = pkgs.writeText "nixarchy-arch-map.json" (
    builtins.toJSON (
      lib.mapAttrs' (name: app: lib.nameValuePair app.arch name) (
        lib.filterAttrs (_: a: a ? arch) available
      )
    )
  );

  # Built with a script rather than string-concatenated in Nix, because it has
  # to read upstream's menu to carry each row's label and icon across.
  #
  # This is not cosmetic. MenuModel.js normalizes every entry before merging --
  # `label: value.label || id` and `icon: value.icon || ""` -- and then copies
  # ALL keys of the override over the default. So an override that omits a
  # label does not inherit upstream's; it replaces it with the raw id, and the
  # menu renders "install.ai.chatgpt" instead of "ChatGPT Desktop".
  # Quattro split the AI rows into Desktop and CLI. menuDefaults renames the
  # tag's ids, and menuUserFields must follow the same rename (#2260).
  aiRenames = {
    "install.ai.amp" = "install.ai.desktop.amp";
    "install.ai.chatgpt" = "install.ai.desktop.chatgpt";
    "install.ai.grok-bot" = "install.ai.desktop.grok-bot";
    "install.ai.hermes" = "install.ai.desktop.hermes";
    "install.ai.lm-studio" = "install.ai.desktop.lm-studio";
    "install.ai.ollama" = "install.ai.cli.ollama";
    "install.ai.openclaw" = "install.ai.desktop.openclaw";
    "install.ai.perplexity" = "install.ai.desktop.perplexity";
    "install.ai.t3-code" = "install.ai.desktop.t3-code";
    "remove.ai.hermes" = "remove.ai.desktop.hermes";
    "remove.ai.ollama" = "remove.ai.cli.ollama";
    "remove.ai.perplexity" = "remove.ai.desktop.perplexity";
  };

  menuDefaults =
    pkgs.runCommand "nixarchy-omarchy-menu.jsonc"
      {
        nativeBuildInputs = [ pkgs.python3 ];
        inherit overrideSpec archMap;
        aiRenames = builtins.toJSON aiRenames;
        upstreamMenu = "${cfg.package}/share/omarchy/default/omarchy/omarchy-menu.jsonc";
      }
      ''
        python3 - "$upstreamMenu" "$overrideSpec" "$archMap" "$out" <<'PY'
        import json, os, re, sys

        upstream_path, spec_path, archmap_path, out_path = sys.argv[1:5]

        def strip_jsonc(raw):
            # The same two transformations MenuModel.js applies.
            raw = re.sub(r"^\s*//[^\n]*(\n|$)", "", raw, flags=re.M)
            return re.sub(r",(\s*[}\]])", r"\1", raw)

        upstream = json.loads(strip_jsonc(open(upstream_path).read()))
        overrides = json.load(open(spec_path))
        optional = {k for k, v in overrides.items() if v.pop("ifUpstream", False)}
        arch_map = json.load(open(archmap_path))

        # Quattro split AI rows into Desktop and CLI; keep the tag's IDs in the source data.
        if "install.ai.desktop.amp" in upstream:
            renamed = json.loads(os.environ["aiRenames"])
            overrides = {renamed.get(k, k): v for k, v in overrides.items()}
            optional = {renamed.get(k, k) for k in optional}

        # Upstream's `omarchy-pkg-*` guards, which the menu answers from the PATH (#1301).
        PKG_GUARD = re.compile(r"\bomarchy-pkg-(present|missing)\b")

        # A Remove row upstream made a submenu is browsed into, so no rule gives it an action (#1329).
        def guarded_parent(row_id, row):
            return (row_id.startswith("remove.") and PKG_GUARD.search(str(row.get("when", "")))
                    and any(k.startswith(row_id + ".") for k in upstream))

        # Upstream's remove.* rows name their app only in their `when`, as
        # `omarchy-pkg-present <arch-package>`. Deriving the overrides from
        # that keeps them tracking upstream instead of being hand-listed here,
        # and means a row upstream adds is picked up on the next bump.
        for row_id, row in upstream.items():
            if (not row_id.startswith("remove.") or row_id in overrides
                    or guarded_parent(row_id, row)):
                continue
            m = re.search(r"omarchy-pkg-present\s+([a-z0-9._@+-]+)", str(row.get("when", "")))
            if not m:
                continue
            app = arch_map.get(m.group(1))
            if not app:
                continue
            overrides[row_id] = {
                "action": f"nixarchy-app-disable {app}",
                # Show the row only when the app is actually selected, which is
                # what upstream's `omarchy-pkg-present` meant.
                "when": (
                    "grep -qE '^[[:space:]]*" + app
                    + "\\.enable' $HOME/.config/nixarchy/apps.nix"
                ),
                "description": "Remove from your app selection, then Apply changes",
            }

        # A Remove row whose Install sibling nixarchy rewired to the selection
        # undoes it the same way, whatever upstream's `when` spelled (#1304).
        # Runs after the pkg-present rule, so rows that rule mapped keep theirs.
        for row_id, row in list(upstream.items()):
            if (not row_id.startswith("remove.") or row_id in overrides
                    or guarded_parent(row_id, row)):
                continue
            sibling = overrides.get("install." + row_id[len("remove."):], {})
            m = re.fullmatch(
                r"nixarchy-(app|service)-enable ([a-z0-9._-]+)",
                str(sibling.get("action", "")),
            )
            if not m:
                continue
            kind, ident = m.groups()
            if kind == "app":
                when = ("grep -qE '^[[:space:]]*" + ident
                        + "\\.enable' $HOME/.config/nixarchy/apps.nix")
                description = "Remove from your app selection, then Apply changes"
            else:
                when = ("grep -qE '^[[:space:]]*[^#[:space:]].*#@ " + ident
                        + "([[:space:]]|$)' $HOME/.config/nixarchy/services.nix")
                description = "Remove from your services, then Apply changes"
            overrides[row_id] = {
                "action": f"nixarchy-{kind}-disable {ident}",
                "when": when,
                "description": description,
            }
            print(f"sibling rule: {row_id} -> nixarchy-{kind}-disable {ident}")

        # An upstream remove row nixarchy has not ported still runs Arch's script,
        # so it stays hidden however the guard answers. #1304 ports them row by row;
        # a row it overrides is in `overrides` and this leaves it alone.
        for row_id, row in upstream.items():
            if (row_id.startswith("remove.") and row_id not in overrides
                    and PKG_GUARD.search(str(row.get("when", "")))
                    and not guarded_parent(row_id, row)):
                overrides[row_id] = {"when": "false"}

        # A guarded parent shows when any direct child does, and keeps no action (#1329).
        for row_id, row in upstream.items():
            if not guarded_parent(row_id, row):
                continue
            if row_id in overrides:
                sys.exit(f"guarded parent {row_id} was given an override by an earlier rule")
            whens = []
            for k, child in upstream.items():
                if k.startswith(row_id + ".") and "." not in k[len(row_id) + 1:]:
                    whens.append(overrides[k]["when"] if "when" in overrides.get(k, {})
                                 else str(child.get("when", "")))
            visible = [w for w in whens if w != "false"]
            if not visible:
                when = "false"
            elif "" in visible:
                when = "true"
            else:
                when = " || ".join("( " + w + " )" for w in visible)
            overrides[row_id] = {"when": when}

        out = {}
        missing = []
        for row_id, override in overrides.items():
            base = upstream.get(row_id)
            if base is None and row_id in optional:
                continue
            if base is None and not {"label", "icon"} & set(override):
                # A row we target that upstream no longer ships, and we have no
                # name of our own for it -- worth failing on rather than
                # rendering a raw id in the menu.
                missing.append(row_id)
                continue
            merged = dict(override)
            # Carry across EVERY key the override does not state: `full.update`
            # below REPLACES upstream's row in the defaults file, and nothing
            # merges the two afterwards. Omitting `label` would render the raw
            # id, and omitting `action` would leave a row that does nothing.
            # So this is structural, not a workaround for #1305 (#1315).
            if base:
                for key, value in base.items():
                    if key not in merged and value not in ("", [], None):
                        # A row we dim must not also be hidden by upstream's package guard.
                        if key == "when" and "disabled" in merged and PKG_GUARD.search(str(value)):
                            continue
                        merged[key] = value
            out[row_id] = merged

        if missing:
            sys.exit("upstream menu has no rows: " + ", ".join(sorted(missing)))

        # Upstream's own menu with those rows replaced, rather than the rows on
        # their own. This file IS the defaults file the shell reads -- nixarchy
        # points OMARCHY_PATH at a tree carrying it -- so it has to be complete.
        # Written by updating a copy of upstream's, which keeps upstream's row
        # order: the menu renders in the order the object is written.
        full = dict(upstream)
        full.pop("update.bootloader", None)  # The Arch migration can replace UEFI boot entries.
        full.update(out)

        # Our own root goes right after Trigger, not at the end where a new id
        # lands (#1412). Rebuilt rather than moved: a dict has no insert-after.
        if "trigger" not in full:
            sys.exit("upstream menu has no trigger root; cannot place nixarchy")
        full = {
            k: v
            for key, value in full.items() if key != "nixarchy"
            for k, v in (
                [(key, value), ("nixarchy", full["nixarchy"])] if key == "trigger" else [(key, value)]
            )
        }

        header = (
            "// Generated by nixarchy: Omarchy's own menu with the rows that\n"
            "// would run pacman replaced by the Nix app selection.\n"
            "//\n"
            "// This is the DEFAULTS file -- OMARCHY_PATH points at a tree whose\n"
            "// default/omarchy/omarchy-menu.jsonc is this one. Your own file,\n"
            "// ~/.config/omarchy/extensions/omarchy-menu.jsonc, is untouched by\n"
            "// nixarchy and overrides anything here by id, which is exactly what\n"
            "// upstream designed it for. Add rows there, or declare them with\n"
            "// programs.nixarchy.menu.extraEntries to have them generated here.\n"
        )
        open(out_path, "w").write(header + json.dumps(full, indent=2, ensure_ascii=False) + "\n")
        print(f"menu defaults: {len(full)} rows, {len(out)} of them nixarchy's")
        PY
      '';

  # Why: docs/internals/modules/apps.md#the-tree-omarchy-path-points-at
  # The fields a user sets through menu.extraEntries, by id: no catalog may
  # translate those back. A renamed AI id is listed under both names, since
  # only one exists on a given pin (#2260).
  menuUserFields = builtins.toJSON (
    lib.mergeAttrsList (
      lib.mapAttrsToList (
        id: e:
        let
          fields = builtins.filter (f: e ? ${f}) [
            "label"
            "title"
            "description"
          ];
        in
        if fields == [ ] then
          { }
        else
          { ${id} = fields; } // lib.optionalAttrs (aiRenames ? ${id}) { ${aiRenames.${id}} = fields; }
      ) cfg.menu.extraEntries
    )
  );

  omarchyTree = pkgs.runCommand "nixarchy-omarchy-tree" { nativeBuildInputs = [ pkgs.jq ]; } (
    ''
      src=${cfg.package}/share/omarchy
      mkdir -p $out/default/omarchy $out/default/i18n

      # Everything except the one directory on the way to the file, including
      # dotfiles -- .luarc.json and .editorconfig are part of the tree the
      # AGENTS.md in it tells an agent to read.
      shopt -s dotglob
      for entry in "$src"/*; do
        [ "$(basename "$entry")" = default ] || ${
          lib.optionalString (cfg.fileManager.command != null) ''[ "''${entry##*/}" = bin ] || ''
        }ln -s "$entry" $out/
      done
      for entry in "$src"/default/*; do
        case "$(basename "$entry")" in
          omarchy | i18n) ;;
          *) ln -s "$entry" $out/default/ ;;
        esac
      done

      # Why: docs/internals/modules/apps.md#menu-translations-are-merged-into-the-tree
      for dir in "$src"/default/i18n/*; do
        if [ ! -d "$dir" ]; then
          ln -s "$dir" $out/default/i18n/
          continue
        fi
        code=$(basename "$dir")
        mkdir -p $out/default/i18n/$code
        for f in "$dir"/*; do
          [ "$(basename "$f")" = menu.json ] || ln -s "$f" $out/default/i18n/$code/
        done
        [ -e "$dir/menu.json" ] || continue
        ours=${../pkgs/omarchy/i18n}/$code.json
        [ -e "$ours" ] || ours=/dev/null
        jq -s --argjson user ${lib.escapeShellArg menuUserFields} \
          'reduce ($user | to_entries[]) as $u ((.[0] * (.[1] // {}));
             if has($u.key) then .[$u.key] |= del(.[$u.value[]]) | if .[$u.key] == {} then del(.[$u.key]) else . end else . end)' \
          "$dir/menu.json" "$ours" \
          > $out/default/i18n/$code/menu.json
      done

      # -r: quattro ships a directory here (sudo-no-update).
      cp -r --no-preserve=mode "$src"/default/omarchy/* $out/default/omarchy/
      cp --no-preserve=mode ${menuDefaults} $out/default/omarchy/omarchy-menu.jsonc
    ''
    + lib.optionalString (cfg.fileManager.command != null) ''
      mkdir "$out/bin"
      shopt -s nullglob
      for entry in "$src"/bin/*; do
        case "''${entry##*/}" in
          omarchy-launch-files|omarchy-launch-files-cwd) continue ;;
        esac
        ln -s "$entry" "$out/bin/"
      done
      ln -s "${cfg.fileManagerLaunchers.omarchy-launch-files}/bin/omarchy-launch-files" "$out/bin/"
      ln -s "${cfg.fileManagerLaunchers.omarchy-launch-files-cwd}/bin/omarchy-launch-files-cwd" "$out/bin/"
    ''
  );

in
{
  options.programs.nixarchy = {
    # Declared as individual options rather than one submodule holding them
    # all: evaluating an outer submodule's _module.freeformType forces config,
    # and config here defines programs.* for the module-backed apps, which is
    # a cycle. One option per app has no such wrapper to evaluate.
    apps =
      lib.mapAttrs (
        name: app:
        lib.mkOption {
          type = lib.types.submodule { options = appModule name app; };
          default = { };
          description = "${app.label} (${app.category}).";
        }
      ) available
      # An apps.nix written before an app became unavailable still says
      # `<name>.enable = true`. Without an option that is an evaluation error
      # that stops the whole rebuild; with one it is a warning (#1201). Not
      # appModule: for an entry that keeps `attr` it would add a package option
      # defaulting to the package that made it unavailable.
      // lib.mapAttrs (
        _: app:
        lib.mkOption {
          type = lib.types.submodule {
            options.enable = lib.mkEnableOption "${app.label} (not available on NixOS)";
          };
          default = { };
          description = "${app.label}: not available on NixOS. ${app.unavailable}";
        }
      ) unavailable;

    omarchyApps.enable = lib.mkOption {
      type = lib.types.bool;
      default = cfg.preinstalls;
      defaultText = lib.literalExpression "config.programs.nixarchy.preinstalls";
      description = "Omarchy's own default applications (Hype, Signed, Monologue, Cards, Checkmate, Omacalc, Omacut, Omawrite, Aether). Follows `preinstalls`. A line in apps.nix still turns any one of them off.";
    };

    # ---- the per-package escape (#530) --------------------------------
    #
    # The machine follows one channel; this is how a single package comes
    # from the other one.
    #
    # ## Why a module argument and not an overlay
    #
    # An overlay rewrites every reverse-dependency, so pulling one package
    # from another channel would rebuild everything that depends on it. This
    # hands the other package set to modules as `pkgsOther` and touches
    # nothing else: the blast radius is exactly the attributes someone names.
    #
    # It is also the shape that keeps the user's choice on top. Nothing here
    # moves `pkgs`. A machine on stable stays on stable, and the only packages
    # that come from anywhere else are the ones written down.
    #
    # ## The cost, which the docs must state and the tools must print
    #
    # Two channels share NOTHING in the store, even at identical versions.
    # Measured 2026-09-10: btop, same version, 0 shared paths, 51 MB
    # duplicated; vlc 3.0.23-2, same version, 0 shared paths, 1.5 GB. So this
    # is a deliberate per-package decision and never a default.
    #
    # ## What it cannot do
    #
    # Packages only. A NixOS *module* comes from the package set the system is
    # evaluated with, and `disabledModules` plus a foreign import is a footgun
    # this does not hand anyone -- so an `option` row cannot cross channels
    # and the tooling says so rather than half-working.
    otherChannel = {
      flake = lib.mkOption {
        type = lib.types.nullOr lib.types.raw;
        default = null;
        example = lib.literalExpression "inputs.nixpkgs-unstable";
        description = ''
          A second nixpkgs flake input, made available to this configuration
          as the module argument `pkgsOther`.

          Null by default, which is the answer for almost every machine.
          Nothing on it is used unless a configuration names `pkgsOther`.

          Set it to the OTHER channel from the one this machine follows: a
          stable machine points it at unstable, and the reverse. Adding it
          costs nothing until something references `pkgsOther`; each package
          that does costs its whole closure, because the two channels share no
          store paths even at identical versions.
        '';
      };

      config = lib.mkOption {
        type = lib.types.attrs;
        # Only the keys this pkgs has: a machine with allowUnfree and no
        # predicate (the usual one) made `inherit` throw on reading the default.
        default = builtins.intersectAttrs {
          allowUnfree = null;
          allowUnfreePredicate = null;
        } pkgs.config;
        defaultText = lib.literalExpression "{ inherit (pkgs.config) allowUnfree allowUnfreePredicate; }";
        description = ''
          nixpkgs config for the other channel. Defaults to carrying this
          machine's unfree answer across, because a package that is allowed
          here and refused there would fail with nixpkgs' unfree message and
          nothing pointing at the cause.

          Overlays are deliberately NOT carried over: nixarchy's overlay
          builds Omarchy against the package set it is applied to, and doing
          that twice is a second full desktop nobody asked for.
        '';
      };
    };

    menu.default = lib.mkOption {
      type = lib.types.enum [
        "omarchy"
        "nixarchy"
      ];
      default = "omarchy";
      example = "nixarchy";
      description = ''
        Which menu is on at the first login. `"omarchy"` keeps Omarchy's own
        menu and installs nixarchy-menu without turning it on; `"nixarchy"`
        turns nixarchy-menu on, once, in its place. Switch either way later
        from Setup > Defaults > Menu.

        This only decides the first login: a machine that already has
        nixarchy-menu on keeps it. Setting
        `programs.nixarchy.defaultPlugins.menu = false` removes nixarchy-menu
        entirely, whatever this says.
      '';
    };

    menu.extraEntries = lib.mkOption {
      type = lib.types.attrsOf (lib.types.attrsOf lib.types.anything);
      default = { };
      example = lib.literalExpression ''
        {
          "personal" = { icon = ""; label = "Personal"; };
          "personal.notes" = { icon = "󰎞"; label = "Notes"; action = "omarchy-launch-editor ~/notes"; };
        }
      '';
      description = ''
        Extra rows merged into the menu defaults nixarchy generates, keyed
        by dotted id. Reuse an existing id to override it. Your own
        ~/.config/omarchy/extensions/omarchy-menu.jsonc is untouched and
        still overrides anything here by id.

        A row's parent is its id minus the last dotted segment unless it
        sets `parent`, and the parent has to be a row too: `personal.notes`
        needs a `personal` row, or it can only be found by search. A row
        with an `action` runs it rather than opening, so it cannot have
        children.
      '';
    };

    flake = lib.mkOption {
      type = lib.types.str;
      default = "/etc/nixos";
      example = "/home/alice/nixos-config";
      description = ''
        Flake directory that `nixarchy-apply` copies the app selection into
        before rebuilding.

        A flake cannot read a file outside its own source tree, so the
        generated ~/.config/nixarchy/apps.nix has to be copied in rather than
        imported from $HOME. Import the copy from your flake:

            imports = [ ./nixarchy-apps.nix ];
      '';
    };

    vm.prebuild = lib.mkOption {
      type = lib.types.listOf (
        lib.types.enum (builtins.attrNames (import ../data/microvm-templates.nix))
      );
      default = [ ];
      example = [
        "agent-claude"
        "python"
      ];
      description = ''
        Disposable VM templates whose runners are built at `nixarchy-apply`,
        so `nixarchy vm run` starts them without evaluating a flake or using
        the network. Each one adds its runner's closure to the system (about
        1.6 GiB for `shell`, 17.7 GiB for `nixarchy-desktop`).

        Without this, only the first start of each VM after a nixarchy update
        evaluates the flake; later starts reuse the runner that VM has. A
        nixarchy from a dirty tree evaluates every time.

        The runner is built from this system's own inputs, so a host that
        makes nixarchy's nixpkgs follow its own gets a runner built with that
        nixpkgs. With NIXPKGS_ALLOW_UNFREE set, `run` starts `agent-claude`
        from a second runner, the one with claude-code; the other templates
        use the same runner as an ordinary run. Both need a system that
        allows unfree. A prebuilt runner is not used on a machine without
        KVM, or when nixarchy came from a dirty tree; those runs build as
        before.
      '';
    };
  };

  config = lib.mkMerge [
    {
      # OUTSIDE the mkIf below, and that is not a style choice (#530).
      #
      # `_module.args` is what the module system uses to build the arguments
      # every module is called with. Defining one under `mkIf cfg.enable`
      # means evaluating the condition needs `config`, which needs the
      # modules, which need their arguments -- infinite recursion, reported
      # somewhere unhelpful.
      #
      # A `throw` rather than `null` when no other channel is configured:
      # `pkgsOther` is only ever forced by a configuration that named it, and
      # the person who wrote `pkgsOther.helix` deserves a sentence telling
      # them what to add, not `attribute 'helix' missing`.
      _module.args.pkgsOther =
        if cfg.otherChannel.flake == null then
          throw ''
            nixarchy: something in this configuration refers to `pkgsOther`,
            and no other channel is configured. Add a second nixpkgs to your
            flake and point the option at it:

                inputs.nixpkgs-other.url = "github:NixOS/nixpkgs/nixos-unstable";

                programs.nixarchy.otherChannel.flake = inputs.nixpkgs-other;

            The two channels share no store paths even at identical versions,
            so each package taken from the other one costs its whole closure.
          ''
        else
          import cfg.otherChannel.flake {
            inherit (pkgs.stdenv.hostPlatform) system;
            config = cfg.otherChannel.config;
          };
    }

    (lib.mkIf cfg.enable (
      lib.mkMerge [
        appModuleConfig
        (lib.mkIf cfg.omarchyApps.enable {
          programs.nixarchy.apps = lib.genAttrs preinstallIds (_: {
            enable = lib.mkDefault true;
          });
        })
        (lib.mkIf (cfg.apps.offline-voice.enable && omarchyHas available.offline-voice) {
          # Where Omarchy's voice code looks (#2468).
          environment.pathsToLink = [
            "/lib/omarchy-speech"
            "/lib/omarchy-voice"
            "/share/omarchy-speech"
            "/share/omarchy-voice"
          ];
        })
        (lib.mkIf cfg.apps.hex.enable {
          # Upstream's unit. Declared here, because `systemctl --user enable` would
          # link a store path that a clean-up deletes. `hex start` writes the file
          # it waits for, so it stays off for a user who did not choose Hex.
          systemd.user.services.hex = {
            description = "Hex background dictation";
            partOf = [ "graphical-session.target" ];
            after = [ "graphical-session.target" ];
            wantedBy = [ "graphical-session.target" ];
            startLimitIntervalSec = 60;
            startLimitBurst = 5;
            # %D: Hex keeps its data under $XDG_DATA_HOME, or ~/.local/share.
            unitConfig.ConditionPathExists = "%D/hex/session.env";
            serviceConfig = {
              Type = "notify";
              NotifyAccess = "main";
              ExecStart = "${cfg.apps.hex.package}/bin/hex service";
              EnvironmentFile = "-%D/hex/session.env";
              Restart = "on-failure";
              RestartSec = 3;
              TimeoutStopSec = 30;
              UMask = "0077";
            };
          };
        })
        (lib.mkIf cfg.apps.retroarch.enable {
          environment.pathsToLink = [
            "/share/retroarch/cores"
            "/share/libretro"
          ];
        })
        {
          # What OMARCHY_PATH resolves to on this machine. modules/home.nix reads
          # it across from here for the same reason it reads localAi.resolved:
          # the value is computed from the app selection, which only this module
          # can see, and a home-manager configuration with no NixOS module falls
          # back to the package's own tree.
          programs.nixarchy.tree = omarchyTree;

          # nixarchy defaults allowUnfree on, so reaching this warning means it
          # was deliberately turned back off. Keep it: that user is exactly the
          # one who needs the predicate escape hatch named.
          warnings =
            lib.optional (needsUnfree && !(config.nixpkgs.config.allowUnfree or false)) ''
              nixarchy: an enabled app is unfree but nixpkgs.config.allowUnfree is
              off, so the build will fail with a licence error. nixarchy defaults it
              on; something in your configuration sets it false. Allow it, or add just
              this app to nixpkgs.config.allowUnfreePredicate.
            ''
            ++ lib.mapAttrsToList (
              name: app:
              "nixarchy: ${app.label} is enabled (normally in ~/.config/nixarchy/apps.nix) but is not available on NixOS: ${app.unavailable} It installs nothing; remove `${name}.enable`."
            ) (lib.filterAttrs (name: _: cfg.apps.${name}.enable) unavailable)
            ++ lib.mapAttrsToList (
              name: app:
              "nixarchy: ${app.label} is enabled (normally in ~/.config/nixarchy/apps.nix) but needs a newer Omarchy than ${cfg.package.version}. It installs nothing until then; remove `${name}.enable` to silence this."
            ) (lib.filterAttrs (name: app: cfg.apps.${name}.enable && !omarchyHas app) available);

          # Exported so the Home Manager module can seed it, and so a user can
          # always diff their file against the current full list.
          environment.etc = {
            "nixarchy/apps-template.nix".source = appsTemplate;
            "nixarchy/services-template.nix".source = servicesTemplate;
            "nixarchy/advanced-template.nix".source = advancedTemplate;
            "nixarchy/home-template.nix".source = homeTemplate;
            "nixarchy/home-apps-template.nix".text = homeAppsTemplateText;
            # The generated defaults, exported so CI and `nixarchy-doctor` can
            # read what this machine's menu actually says without resolving
            # OMARCHY_PATH. The tree below is what the shell reads.
            "nixarchy/omarchy-menu.jsonc".source = menuDefaults;
          };

          # lowPrio on every segment nixarchy brings unasked, so a user's own copy
          # wins any binary it shares (#1167, as #809). Default apps in appPackages
          # are lowPrio too, even when picked by hand; other picks stay normal.
          environment.systemPackages =
            map lib.lowPrio [
              # Why: docs/internals/modules/apps.md#the-doctor-and-verify-which-until-now-were-flake-a
              nixarchyPkgs.nixarchy-doctor
              nixarchyPkgs.nixarchy-verify
              nixarchyPkgs.nixarchy-explain
              nixarchyPkgs.nixarchy-location
            ]
            # The default agent's own package, when the configuration names one.
            #
            # ids and attributes are omarchy-default-agent's `attr_for`, kept in
            # step by hand. That command installs an agent through nixarchy-pkg-add
            # when someone picks one from the menu; this is the same decision made
            # in the configuration instead, so it reproduces on the next machine.
            #
            # Antigravity is absent on nixos-26.05, so its two names add no
            # package there while the option and migration remain evaluable.
            # `claude-code` is unfree, so defaultAgent = "claude" without
            # programs.nixarchy.allowUnfree fails to evaluate with nixpkgs' own
            # message naming the package. That is the right failure: the
            # alternative is a missing agent and an Ask menu that never appears.
            ++ map lib.lowPrio (
              lib.optional
                (
                  cfg.defaultAgent != null
                  && (cfg.defaultAgent != "agy" && cfg.defaultAgent != "gemini" || pkgs ? antigravity-cli)
                )
                {
                  # Three of the eight are named after their own command, which is
                  # the whole reason omarchy-agent can look for `$agent` on PATH.
                  inherit (pkgs) opencode crush;
                  codex = carried.codex or pkgs.codex;

                  claude = pkgs.claude-code;
                  agy = pkgs.antigravity-cli;
                  gemini = pkgs.antigravity-cli;
                  copilot = pkgs.github-copilot-cli;
                  grok = pkgs.grok-cli;
                }
                .${cfg.defaultAgent}
            )
            ++ map lib.lowPrio [

              # Why: docs/internals/modules/apps.md#uncomments-one-app-in-config-nixarchy-apps-nix
              (pkgs.writeShellApplication {
                name = "nixarchy-catalogue-diff";
                runtimeInputs = [
                  pkgs.gnugrep
                  pkgs.gnused
                  pkgs.coreutils
                  pkgs.util-linux # flock
                  cfg.package # omarchy-notification-send
                ];
                text = ''
                  ${writerLock}
                  add=false
                  # --add-one <part> <id>: just that row (#843). What
                  # nixarchy-service-enable calls when a file predates a row.
                  only_part=""
                  only_id=""
                  usage() {
                    echo "usage: nixarchy-catalogue-diff [--add | --add-one apps|services|advanced <id>]" >&2
                    exit 2
                  }
                  case "''${1:-}" in
                    --add) add=true ;;
                    --add-one)
                      add=true
                      only_part="''${2:-}"
                      only_id="''${3:-}"
                      case "$only_part" in apps | services | advanced) ;; *) usage ;; esac
                      case "$only_id" in *[!a-z0-9_.-]* | "") usage ;; esac
                      ;;
                    "") ;;
                    *) usage ;;
                  esac
                  refused=false

                  # Global, so the EXIT trap still sees it (CLAUDE.md §5).
                  tmp=""
                  trap 'nx_unlock; rm -f "$tmp"' EXIT
                  [ "$add" = true ] && nx_lock

                  dir="''${XDG_CONFIG_HOME:-$HOME/.config}/nixarchy"
                  total=0

                  for part in apps services advanced; do
                    [ -z "$only_part" ] || [ "$part" = "$only_part" ] || continue
                    user="$dir/$part.nix"
                    tpl="''${NIXARCHY_TEMPLATES:-/etc/nixarchy}/$part-template.nix"
                    if [ -n "$only_id" ]; then
                      [ -f "$user" ] || { echo "no $user" >&2; exit 1; }
                      [ -f "$tpl" ] || { echo "no $tpl" >&2; exit 1; }
                    fi
                    [ -f "$user" ] && [ -f "$tpl" ] || continue

                    # Compared by marker, never by line: the file's own header
                    # invites reformatting, reordering and annotating, so anything
                    # positional would report a file somebody had tidied as full of
                    # holes. A marker with a space after #@ is a catalogue row; the
                    # others -- #@pkg, #@opt, #@pkgs-begin -- are the user's own and
                    # a template never has them.
                    missing=$(
                      comm -23 \
                        <(grep -oE "#@ [a-z0-9_.-]+" "$tpl" | sort -u) \
                        <(grep -oE "#@ [a-z0-9_.-]+" "$user" | sort -u)
                    )
                    if [ -n "$only_id" ]; then
                      # Here-strings, not pipes: under pipefail a grep -q that
                      # stops reading early can fail the pipeline it ends.
                      have=$(grep -oE "#@ [a-z0-9_.-]+" "$user" || true)
                      offer=$(grep -oE "#@ [a-z0-9_.-]+" "$tpl" || true)
                      if grep -qxF "#@ $only_id" <<<"$have"; then
                        echo "$part.nix already has $only_id"
                        exit 0
                      fi
                      grep -qxF "#@ $only_id" <<<"$offer" || {
                        echo "no $only_id in $tpl" >&2
                        exit 1
                      }
                      missing="#@ $only_id"
                    fi
                    [ -n "$missing" ] || continue

                    count=$(printf '%s\n' "$missing" | grep -c . || true)
                    total=$((total + count))
                    echo "$part.nix is missing $count:"

                    rows=""
                    while IFS= read -r marker; do
                      [ -n "$marker" ] || continue
                      echo "  ''${marker#\#@ }"
                      row=$(grep -F -- "$marker" "$tpl" | head -1)
                      # App rows are written relative to programs.nixarchy.apps,
                      # which they sit inside in the template. Appended at the end
                      # of a file they would be outside it -- harmless while
                      # commented and broken the moment somebody uncommented one.
                      # Written in full they are correct wherever they land. A
                      # second `programs.nixarchy.apps = { }` block would not be:
                      # two definitions of one attribute in one set is an error,
                      # not a merge.
                      if [ "$part" = apps ]; then
                        row=$(printf '%s' "$row" |
                          sed -E "s/^([[:space:]]*#[[:space:]]*)/\1programs.nixarchy.apps./")
                      fi
                      rows="$rows$row
                  "
                    done <<MARKERS
                  $missing
                  MARKERS

                    if [ "$add" = true ]; then
                      # Before the module's closing brace, not after it. Appending
                      # to the end of the file puts the rows outside the attrset,
                      # where they parse -- they are comments -- and stop parsing
                      # the moment somebody uncomments one, because that is content
                      # after the final `}`. Which is the same trap the full-path
                      # rewrite above exists to avoid, one line further down.
                      # `|| true`: no match is the case handled below, and under
                      # errexit and pipefail it used to end the script there, in
                      # silence, before the explanation (#1276).
                      close=$(grep -n "^}" "$user" | tail -1 | cut -d: -f1 || true)
                      if [ -z "$close" ]; then
                        echo "  $user has no closing brace on its own line;" >&2
                        echo "  add these by hand rather than let this guess:" >&2
                        printf '%s' "$rows" >&2
                        refused=true
                        continue
                      fi
                      mkdir -p "$nx_state"
                      tmp=$(mktemp -p "$nx_state")
                      head -n "$((close - 1))" "$user" >"$tmp"
                      {
                        echo ""
                        echo "  # ── Added by nixarchy-catalogue-diff, $(date +%Y-%m-%d) ──"
                        printf '%s' "$rows"
                      } >>"$tmp"
                      tail -n "+$close" "$user" >>"$tmp"
                      nx_put "$tmp" "$user"
                      echo "  appended to $user"
                    fi
                  done

                  if [ -n "$only_id" ]; then
                    [ "$refused" = false ] || exit 1
                    exit 0
                  fi

                  if [ "$total" -eq 0 ]; then
                    echo "your files have everything the catalogue offers"
                    exit 0
                  fi

                  if [ "$add" = false ]; then
                    echo ""
                    echo "Run 'nixarchy-catalogue-diff --add' to append these as"
                    echo "commented-out lines. Nothing you have written changes:"
                    echo "only new lines, at the end, under a dated heading."
                  fi
                  [ "$refused" = false ]
                '';
              })

              (pkgs.writeShellApplication {
                name = "nixarchy-service-enable";
                runtimeInputs = [
                  pkgs.gnused
                  pkgs.gnugrep
                  pkgs.coreutils
                  pkgs.gum
                  pkgs.openssh
                  pkgs.curl
                  pkgs.jq
                  pkgs.gawk
                  cfg.package
                  pkgs.util-linux # flock
                ];
                text = ''
                  ${writerLock}
                  file="''${XDG_CONFIG_HOME:-$HOME/.config}/nixarchy/services.nix"

                  # Callers (nixarchy-microvm) read this to learn that a missing
                  # row heals itself, so keep "usage:" and "missing" in it (#843).
                  case "''${1:-}" in
                    -h | --help)
                      echo "usage: nixarchy-service-enable <service-id>"
                      echo "  A row missing from services.nix is added from /etc/nixarchy/services-template.nix."
                      exit 0
                      ;;
                  esac

                  id="''${1:?usage: nixarchy-service-enable <service-id>}"

                  # Validated before it reaches sed and grep, which the app scripts
                  # do not do: the id is interpolated into a regex, and an id with a
                  # slash or a bracket in it would either fail obscurely or match
                  # something nobody meant. Ids come from data/services.nix and look
                  # like this; anything else is a typo or a caller with a bug.
                  case "$id" in
                    *[!a-z0-9_-]* | "")
                      echo "nixarchy: '$id' is not a service id" >&2
                      exit 2
                      ;;
                  esac

                  [ -f "$file" ] || { echo "no $file -- log in again to have it created" >&2; exit 1; }

                  live_row="^[[:space:]]*[^#[:space:]].*#@ $id([[:space:]]|\$)"
                  tmp=""
                  gate_ran=""
                  trap 'nx_unlock; rm -f "$tmp"' EXIT

                  # No terminal, a cancel and a refused prompt are all a non-zero gum, so all refuse.
                  refuse() {
                    echo "nixarchy: $1" >&2
                    echo "  $file is unchanged." >&2
                    exit 1
                  }

                  authorize_key() {
                    # Called as an `if` condition, where set -e is off, so each step says so itself.
                    ssh-keygen -lf /dev/stdin <<<"$1" >/dev/null 2>&1 || return 1
                    mkdir -p "$HOME/.ssh" || return 1
                    chmod 700 "$HOME/.ssh" || return 1
                    touch "$HOME/.ssh/authorized_keys" || return 1
                    chmod 600 "$HOME/.ssh/authorized_keys" || return 1
                    if ! grep -qxF "$1" "$HOME/.ssh/authorized_keys"; then
                      # A last line with no newline would swallow this key, and passwords are about to go off.
                      if [ -s "$HOME/.ssh/authorized_keys" ] && [ -n "$(tail -c 1 "$HOME/.ssh/authorized_keys")" ]; then
                        echo >>"$HOME/.ssh/authorized_keys" || return 1
                      fi
                      echo "$1" >>"$HOME/.ssh/authorized_keys" || return 1
                    fi
                  }

                  openssh_gate() {
                    local facts="''${NIXARCHY_SSH_FACTS:-${sshFacts}}"
                    local keys="$HOME/.ssh/authorized_keys" me sshd_on home_read sources declared
                    local github paste user key fetched added=0
                    me=$(id -un) || refuse "cannot tell who is running this"
                    sshd_on=$(jq -r .sshdOn "$facts") || refuse "cannot read $facts"
                    home_read=$(jq -r .homeRead "$facts") || refuse "cannot read $facts"
                    sources=$(jq -r '.otherSources | join(", ")' "$facts") || refuse "cannot read $facts"
                    declared=$(jq -r --arg u "$me" '.declaredUsers | index($u) != null' "$facts") || refuse "cannot read $facts"

                    # 1. The lockout case: other accounts may be logging in with passwords, and a
                    # yes from this person cannot show that nobody loses access.
                    if [ "$sshd_on" = true ]; then
                      echo "sshd is already on, and not from this menu row." >&2
                      echo "To turn passwords off, add these to your own config:" >&2
                      echo "  services.openssh.settings.PasswordAuthentication = false;" >&2
                      echo "  services.openssh.settings.KbdInteractiveAuthentication = false;" >&2
                      refuse "if you just turned the row off, run nixarchy-apply first"
                    fi

                    echo "Passwords go off for every account, not only yours."

                    # 2. First, because a forced authorizedKeysFiles may omit the two defaults.
                    if [ -n "$sources" ]; then
                      echo "sshd also reads keys from: $sources. This cannot see those."
                      gum confirm "Do they hold a key for $me?" ||
                        refuse "no key confirmed in $sources"
                      return 0
                    fi

                    # 3. ssh-keygen and not -s: a comment-only file holds no key.
                    if [ "$declared" = true ]; then
                      echo "Using the key declared for $me in users.users.$me.openssh.authorizedKeys."
                      return 0
                    fi
                    if [ "$home_read" = true ] && ssh-keygen -lf "$keys" >/dev/null 2>&1; then
                      echo "Using the key in $keys."
                      return 0
                    fi

                    # 4. A key written to the home file would not be read.
                    if [ "$home_read" != true ]; then
                      refuse "sshd does not read $keys here. Add a key to users.users.$me.openssh.authorizedKeys and run nixarchy-apply first"
                    fi

                    # 5. Ask, in upstream's order.
                    echo "sshd needs a key from you first."
                    github=$(omarchy-i18n sshd.keyFromGithub) || refuse "cannot read the prompts"
                    paste=$(omarchy-i18n sshd.keyPaste) || refuse "cannot read the prompts"
                    no_key="no key added. Keys go in $keys or users.users.$me.openssh.authorizedKeys. If you only want sshd's host key for sops, declare services.openssh yourself"
                    case $(gum choose "$github" "$paste" --header "$(omarchy-i18n sshd.howToAddKey)" || true) in
                      "$github")
                        user=$(gum input --prompt "$(omarchy-i18n sshd.githubUserPrompt)" --placeholder "username") || refuse "$no_key"
                        case "$user" in
                          "" | -* | *[!A-Za-z0-9-]*) refuse "'$user' is not a GitHub username" ;;
                        esac
                        # Quattro's sync imports and enrolls in one fetch, so its Sync row shows and a
                        # key deleted on GitHub goes later (#2185). If it fails, the plain import runs.
                        if command -v omarchy-security-ssh-sync >/dev/null; then
                          if omarchy-security-ssh-sync "$user" >/dev/null; then
                            added=$(grep -ciF " github:$user:" "$keys") || added=0
                          else
                            echo "nixarchy: could not enroll $user for GitHub key sync; importing the keys once instead." >&2
                          fi
                        fi
                        if [ "$added" -eq 0 ]; then
                          fetched=$(curl -fsSL "https://github.com/$user.keys") || refuse "could not fetch keys for '$user'"
                          while IFS= read -r key; do
                            [ -n "$key" ] || continue
                            if authorize_key "$key"; then added=$((added + 1)); fi
                          done <<<"$fetched"
                        fi
                        ;;
                      "$paste")
                        key=$(gum input --prompt "$(omarchy-i18n sshd.publicKeyPrompt)" --placeholder "ssh-ed25519 AAAA... you@host") || refuse "$no_key"
                        if authorize_key "$key"; then added=1; fi
                        ;;
                      *) refuse "$no_key" ;;
                    esac
                    [ "$added" -gt 0 ] || refuse "$no_key"
                    echo "Added $added key(s) to $keys."
                  }

                  if [ "$id" = openssh ] && ! grep -qE "$live_row" "$file"; then
                    openssh_gate
                    gate_ran=1
                  fi

                  nx_lock
                  if [ "$id" = openssh ] && [ -z "$gate_ran" ] && ! grep -qE "$live_row" "$file"; then
                    nx_refuse "services.nix changed while service-enable was running; run it again"
                  fi

                  # A services.nix written before this row existed does not have
                  # it; nothing regenerates the file, so add just that row from
                  # the template, where catalogue-diff puts rows (#843).
                  if ! grep -qE "#@ $id([[:space:]]|\$)" "$file"; then
                    if nixarchy-catalogue-diff --add-one services "$id" 9>&- >/dev/null; then
                      echo "added the $id row from the template"
                    else
                      status=$?
                      [ "$status" -ne 75 ] || exit 75
                      echo "nixarchy: no service '$id' in $file" >&2
                      echo "  The full list is /etc/nixarchy/services-template.nix." >&2
                      exit 1
                    fi
                  fi

                  # Already on if the marked line is not commented out.
                  #
                  # Deliberately not the app scripts' test, which greps for
                  # `^[[:space:]]*<id>.enable` -- that cannot work here, because a
                  # plain entry's line begins with services.flatpak, not with the
                  # id. Asking whether the marked line is live is also the more
                  # honest question: it does not answer "yes" to `enable = false;`.
                  if grep -qE "$live_row" "$file"; then
                    echo "$id is already enabled; run nixarchy-apply to build it"
                    if [ "$id" = openssh ] && grep -qE '^[[:space:]]*services[.]openssh[.]enable.*#@ openssh' "$file"; then
                      echo "passwords are still on for this line; see the SSH section of the manual"
                      echo "  (docs/manual/security.md) before changing it"
                    fi
                    exit 0
                  fi

                  # An old file's row names the plain option and carries a false note (#1611).
                  # Rewriting it here is why a menu pick hardens; a live row never reaches this.
                  old='^[[:space:]]*#[[:space:]]*services[.]openssh[.]enable.*#@ openssh([[:space:]]|$)'
                  if [ "$id" = openssh ] && grep -qE "$old" "$file"; then
                    tpl="''${NIXARCHY_TEMPLATES:-/etc/nixarchy}/services-template.nix"
                    # Must not fall through: the plain line would turn sshd on with passwords.
                    row=$(grep -m1 -E "#@ openssh([[:space:]]|\$)" "$tpl") || refuse "no openssh row in $tpl"
                    mkdir -p "$nx_state"
                    tmp=$(mktemp -p "$nx_state")
                    awk -v old="$old" -v row="$row" '$0 ~ old { print row; next } { print }' "$file" >"$tmp"
                    nx_put "$tmp" "$file"
                  fi

                  nx_sed "$file" -E -e "/#@ $id([[:space:]]|\$)/ s/^([[:space:]]*)# ?/\1/"

                  queued=$(grep -cE "^[[:space:]]*[^#[:space:]].*#@ " "$file" || true)
                  nx_unlock
                  if command -v omarchy-notification-send >/dev/null 2>&1; then
                    omarchy-notification-send -r 8471 -t 8000 -u normal \
                      "$id queued -- not enabled yet" \
                      "$queued selected. Click here, or Install > Apply changes, to review and rebuild." \
                      --exec nixarchy-plugin nixarchy.rebuild || true
                  fi
                  echo "enabled $id in $file ($queued queued)"
                  echo "run 'nixarchy-apply' when you have picked everything you want"
                '';
              })

              (pkgs.writeShellApplication {
                name = "nixarchy-default-install";
                runtimeInputs = [ pkgs.coreutils ];
                text = ''
                  allowunfree=${lib.boolToString (config.nixpkgs.config.allowUnfree or false)}
                  haspredicate=${lib.boolToString (config.nixpkgs.config ? allowUnfreePredicate)}
                  state="''${XDG_STATE_HOME:-$HOME/.local/state}/nixarchy"

                  if [ "''${1:-}" = --settle ]; then
                    PATH=/run/current-system/sw/bin:$PATH
                    rc=0
                    for kind in browser editor; do
                      file="$state/pending-default-$kind"
                      [ -f "$file" ] || continue
                      {
                        IFS= read -r selection || true
                        IFS= read -r command || true
                      } < "$file"
                      probe=$command
                      [ "$command" != helix ] || probe=hx
                      if ! command -v "$probe" >/dev/null 2>&1; then
                        rm -f "$file"
                        echo "nixarchy: the rebuild did not provide $command; $kind default was not set" >&2
                        continue
                      fi
                      if ! "omarchy-default-$kind" "$selection"; then
                        echo "nixarchy: could not set the $kind default; it remains pending" >&2
                        rc=1
                      fi
                    done
                    exit "$rc"
                  fi

                  if [ "$#" -ne 3 ]; then
                    echo "usage: nixarchy-default-install <browser|editor> <selection> <command>" >&2
                    exit 2
                  fi
                  kind=$1 selection=$2 command=$3
                  case "$kind:$selection" in
                    ${
                      let
                        choices = [
                          [
                            "browser"
                            "chrome"
                            "chrome"
                          ]
                          [
                            "browser"
                            "brave"
                            "brave"
                          ]
                          [
                            "browser"
                            "brave-origin"
                            "brave-origin"
                          ]
                          [
                            "browser"
                            "edge"
                            "edge"
                          ]
                          [
                            "browser"
                            "firefox"
                            "firefox"
                          ]
                          [
                            "browser"
                            "zen"
                            "zen"
                          ]
                          [
                            "editor"
                            "code"
                            "vscode"
                          ]
                          [
                            "editor"
                            "sublime_text"
                            "sublime"
                          ]
                          [
                            "editor"
                            "cursor"
                            "cursor"
                          ]
                          [
                            "editor"
                            "zed"
                            "zed"
                          ]
                          [
                            "editor"
                            "helix"
                            "helix"
                          ]
                          [
                            "editor"
                            "vim"
                            "vim"
                          ]
                          [
                            "editor"
                            "emacs"
                            "emacs"
                          ]
                        ];
                      in
                      lib.concatMapStringsSep "\n" (
                        choice:
                        let
                          kind = builtins.elemAt choice 0;
                          selection = builtins.elemAt choice 1;
                          row = builtins.elemAt choice 2;
                        in
                        "${kind}:${selection}) row=${row}; unavailable=${
                          lib.escapeShellArg (apps.${row}.unavailable or "")
                        }; unfree=${lib.boolToString (apps.${row}.unfree or false)} ;;"
                      ) choices
                    }
                    browser:ladybird)
                      echo "nixarchy: install Ladybird from Install > Browser, then set it as the default through XDG settings. Omarchy expects the lowercase ladybird command, while nixpkgs installs Ladybird." >&2
                      exit 1
                      ;;
                    browser:chromium | editor:nvim | editor:plain)
                      echo "nixarchy: $selection already ships in the session" >&2
                      exit 1
                      ;;
                    *) echo "nixarchy: unknown $kind default '$selection'" >&2; exit 1 ;;
                  esac

                  if [ -n "$unavailable" ]; then
                    echo "nixarchy: $unavailable" >&2
                    exit 1
                  fi
                  if [ "$unfree" = true ] && [ "$allowunfree" = false ] && [ "$haspredicate" = false ]; then
                    echo "nixarchy: $row needs programs.nixarchy.allowUnfree = true" >&2
                    exit 1
                  fi
                  nixarchy-app-enable "$row" || exit 1
                  mkdir -p "$state"
                  printf '%s\n%s\n' "$selection" "$command" > "$state/pending-default-$kind"
                  echo "The $kind default takes effect when a rebuild finishes, now or at the next 'nixarchy apply'."
                  exec nixarchy-apply
                '';
              })

              (pkgs.writeShellApplication {
                name = "nixarchy-language-select";
                runtimeInputs = [
                  pkgs.gawk
                  pkgs.gnugrep
                  pkgs.coreutils
                  pkgs.jq
                  pkgs.util-linux # flock
                  cfg.package # omarchy-notification-send
                ];
                text = ''
                  ${writerLock}
                  file="''${XDG_CONFIG_HOME:-$HOME/.config}/nixarchy/services.nix"
                  # Test seam: the baked registry is empty on Omarchy v4.0.4.
                  registry="''${NIXARCHY_LANGUAGE_REGISTRY:-${languageRegistry}}"
                  code="''${1:?usage: nixarchy-language-select <code|null>}"

                  case "$code" in
                    *[!A-Za-z0-9_-]*)
                      echo "nixarchy: '$code' is not a language code" >&2
                      exit 2
                      ;;
                  esac

                  if [ "$code" != null ] && [ "$(jq length "$registry")" = 0 ]; then
                    echo "nixarchy: this Omarchy release has no language list (Setup > Language arrives after v4.0.4)" >&2
                    exit 2
                  fi
                  if [ "$code" != null ] && ! jq -e --arg c "$code" 'has($c)' "$registry" >/dev/null; then
                    echo "nixarchy: unknown language '$code'; known codes:" >&2
                    jq -r 'keys | join(" ")' "$registry" >&2
                    exit 2
                  fi

                  # Global, so the EXIT trap still sees it (CLAUDE.md §5).
                  tmp=""
                  trap 'nx_unlock; rm -f "$tmp"' EXIT
                  nx_lock

                  [ -f "$file" ] || { echo "no $file -- log in again to have it created" >&2; exit 1; }

                  # A commented-out line does not count as live.
                  live='^[[:space:]]*[^#[:space:]].*#@ language([[:space:]]|$)'
                  if [ "$code" = null ]; then
                    clear=1
                  else
                    clear=0
                  fi
                  # Before the module's last closing brace, as nixarchy-catalogue-diff
                  # adds rows: the first `{` may open a multi-line argument set.
                  close=$(grep -n '^}' "$file" | tail -1 | cut -d: -f1 || true)
                  if [ "$clear" = 0 ] && ! grep -qE "$live" "$file" && [ -z "$close" ]; then
                    echo "nixarchy: $file has no closing brace on its own line; add this by hand:" >&2
                    echo "  programs.nixarchy.language = \"$code\";  #@ language" >&2
                    exit 1
                  fi

                  mkdir -p "$nx_state"
                  tmp=$(mktemp -p "$nx_state")
                  awk -v live="$live" -v clear="$clear" -v at="$close" -v new="  programs.nixarchy.language = \"$code\";  #@ language" '
                    $0 ~ live { if (!clear && !done) print new; done = 1; next }
                    !clear && !done && NR == at { print new; done = 1 }
                    { print }
                  ' "$file" >"$tmp"
                  nx_put "$tmp" "$file"

                  if [ "$clear" = 1 ]; then
                    echo "cleared the language in $file; run 'nixarchy-apply' to build it"
                  else
                    echo "set the language to $code in $file"
                    echo "run 'nixarchy-apply' to build it, then pick the language again in Setup > Language"
                  fi
                '';
              })

              (pkgs.writeShellApplication {
                name = "nixarchy-service-disable";
                runtimeInputs = [
                  pkgs.gnused
                  pkgs.gnugrep
                  pkgs.coreutils
                  pkgs.util-linux # flock
                  cfg.package # omarchy-notification-send
                ];
                text = ''
                  ${writerLock}
                  file="''${XDG_CONFIG_HOME:-$HOME/.config}/nixarchy/services.nix"
                  id="''${1:?usage: nixarchy-service-disable <service-id>}"

                  case "$id" in
                    *[!a-z0-9_-]* | "")
                      echo "nixarchy: '$id' is not a service id" >&2
                      exit 2
                      ;;
                  esac

                  trap nx_unlock EXIT
                  nx_lock

                  [ -f "$file" ] || { echo "no $file" >&2; exit 1; }

                  if ! grep -qE "#@ $id([[:space:]]|\$)" "$file"; then
                    echo "nixarchy: no service '$id' in $file" >&2
                    exit 1
                  fi

                  # Comment the marked line back out. Turning a service off is not
                  # the same as uninstalling it: the daemon stops, and whatever it
                  # wrote -- a Syncthing database, an authorised key -- stays where
                  # it is. Removing that is the user's call and not this script's.
                  nx_sed "$file" -E -e "/#@ $id([[:space:]]|\$)/ s/^([[:space:]]*)([^[:space:]#])/\1# \2/"
                  echo "disabled $id in $file"
                  echo "run 'nixarchy-apply' to rebuild without it"
                '';
              })

              (pkgs.writeShellApplication {
                name = "nixarchy-app-enable";
                runtimeInputs = [
                  pkgs.gnused
                  pkgs.gnugrep
                  pkgs.gawk
                  pkgs.coreutils
                  cfg.package # omarchy-notification-send
                  pkgs.util-linux # flock
                ];
                text = ''
                  ${writerLock}
                  file="''${XDG_CONFIG_HOME:-$HOME/.config}/nixarchy/apps.nix"
                  tpl="''${NIXARCHY_TEMPLATES:-/etc/nixarchy}/apps-template.nix"
                  id="''${1:?usage: nixarchy-app-enable <app-id>}"

                  # A menu pick has no terminal, so an error only on stderr is a
                  # pick that silently did nothing. Say it on the desktop too.
                  fail() {
                    nx_unlock
                    echo "nixarchy: $1" >&2
                    if command -v omarchy-notification-send >/dev/null 2>&1; then
                      omarchy-notification-send -u critical "Could not select $id" "$1" || true
                    fi
                    exit 1
                  }

                  case "$id" in
                    *[!a-z0-9_-]* | "") fail "'$id' is not an app id" ;;
                  esac

                  # Global, so the EXIT trap still sees it (CLAUDE.md §5).
                  tmp=""
                  trap 'nx_unlock; rm -f "$tmp"' EXIT
                  nx_lock

                  # Strip one comment prefix from the marked row and enable it.
                  enable_edits=(-E
                    -e "/#@ $id([[:space:]]|\$)/ s/^([[:space:]]*)# ?/\1/"
                    -e "/#@ $id([[:space:]]|\$)/ s/(\.enable[[:space:]]*=[[:space:]]*)false/\1true/"
                  )

                  if [ -f "$file" ]; then
                    ${insertMissingAppRow}

                    if grep -qE "^[[:space:]]*(programs\.nixarchy\.apps\.)?$id\.enable[[:space:]]*=[[:space:]]*true([[:space:]]*;|[[:space:]]*$)" "$file"; then
                      echo "$id is already enabled; run nixarchy-apply to build it"
                      exit 0
                    fi

                    nx_sed "$file" "''${enable_edits[@]}"
                  else
                    if [ -e "$file" ] || [ -L "$file" ]; then
                      fail "$file is not a regular file or a symlink to one; fix the path and try again"
                    fi
                    if [ ! -f "$tpl" ] || [ ! -r "$tpl" ]; then
                      fail "cannot read app catalogue $tpl -- apply or rebuild with the Nixarchy module to restore it"
                    fi
                    grep -qE "#@ $id([[:space:]]|\$)" "$tpl" || fail "no app '$id' in $file or in the catalogue"

                    dir="''${file%/*}"
                    mkdir -p -- "$dir" || fail "cannot create configuration directory $dir"
                    tmp=$(umask 077; mktemp -- "$dir/.apps.nix.XXXXXX") || fail "cannot stage a selection in $dir"
                    sed "''${enable_edits[@]}" -- "$tpl" > "$tmp" || fail "cannot prepare $file from $tpl"
                    if ! ln -T -- "$tmp" "$file"; then
                      if [ -e "$file" ] || [ -L "$file" ]; then
                        fail "$file appeared while preparing the selection; try again"
                      fi
                      fail "cannot publish the selection to $file"
                    fi
                  fi

                  # A menu pick runs with no terminal attached, so stdout goes
                  # nowhere and the pick looks like it did nothing at all. Say so
                  # on the desktop instead. -r keeps repeated picks replacing one
                  # notification rather than stacking a wall of them.
                  queued=$(grep -cE "^[[:space:]]*(programs\.nixarchy\.apps\.)?[a-z0-9_-]+\.enable[[:space:]]*=[[:space:]]*true" "$file" || true)
                  nx_unlock
                  if command -v omarchy-notification-send >/dev/null 2>&1; then
                    # --exec makes the notification clickable: nothing is built
                    # until a rebuild runs, so the notification that says so is
                    # also the way to start it.
                    omarchy-notification-send -r 8471 -t 8000 -u normal \
                      "$id queued -- not installed yet" \
                      "$queued app(s) selected. Click here, or Install > Apply changes, to review and rebuild." \
                      --exec nixarchy-plugin nixarchy.rebuild || true
                  fi
                  echo "enabled $id in $file ($queued queued)"
                  echo "run 'nixarchy-apply' when you have picked everything you want"
                '';
              })

              # The inverse of nixarchy-app-enable: re-comments the line. It only
              # ever touches ~/.config/nixarchy/apps.nix -- never the user's own
              # NixOS configuration, which nixarchy does not own and must not
              # edit. An app stays installed until a rebuild runs.
              (pkgs.writeShellApplication {
                name = "nixarchy-app-disable";
                runtimeInputs = [
                  pkgs.gnused
                  pkgs.gnugrep
                  pkgs.gawk
                  pkgs.coreutils
                  cfg.package
                  pkgs.util-linux # flock
                ];
                text = ''
                  ${writerLock}
                  file="''${XDG_CONFIG_HOME:-$HOME/.config}/nixarchy/apps.nix"
                  tpl="''${NIXARCHY_TEMPLATES:-/etc/nixarchy}/apps-template.nix"
                  id="''${1:?usage: nixarchy-app-disable <app-id>}"

                  fail() {
                    nx_unlock
                    echo "nixarchy: $1" >&2
                    exit 1
                  }

                  case "$id" in
                    *[!a-z0-9_-]* | "")
                      echo "nixarchy: '$id' is not an app id" >&2
                      exit 2
                      ;;
                  esac

                  # Global, so the EXIT trap still sees it (CLAUDE.md §5).
                  tmp=""
                  trap 'nx_unlock; rm -f "$tmp"' EXIT
                  nx_lock

                  [ -f "$file" ] || { echo "no $file" >&2; exit 1; }

                  default_on="${lib.concatStringsSep " " defaultOnIds}"
                  case " $default_on " in
                    *" $id "*)
                      # On by default, so a commented row means on: only a live false turns it off.
                      ${insertMissingAppRow}
                      if grep -qE "^[[:space:]]*(programs\.nixarchy\.apps\.)?$id\.enable[[:space:]]*=[[:space:]]*false([[:space:]]*;|[[:space:]]*$)" "$file"; then
                        echo "$id is already off"
                        exit 0
                      fi
                      nx_sed "$file" -E \
                        -e "/#@ $id([[:space:]]|\$)/ s/^([[:space:]]*)# ?/\1/" \
                        -e "/#@ $id([[:space:]]|\$)/ s/(\.enable[[:space:]]*=[[:space:]]*)true/\1false/"
                      ;;
                    *)
                      if ! grep -qE "#@ $id([[:space:]]|\$)" "$file"; then
                        echo "nixarchy: no app '$id' in $file" >&2
                        exit 1
                      fi

                      if ! grep -qE "^[[:space:]]*(programs\.nixarchy\.apps\.)?$id\.enable[[:space:]]*=[[:space:]]*true([[:space:]]*;|[[:space:]]*$)" "$file"; then
                        echo "$id is not enabled"
                        exit 0
                      fi

                      # Comment the line back out, preserving its indentation.
                      nx_sed "$file" -E -e "/#@ $id([[:space:]]|\$)/ s/^([[:space:]]*)([^[:space:]#])/\1# \2/"
                      ;;
                  esac

                  queued=$(grep -cE "^[[:space:]]*(programs\.nixarchy\.apps\.)?[a-z0-9_-]+\.enable[[:space:]]*=[[:space:]]*true" "$file" || true)
                  nx_unlock
                  if command -v omarchy-notification-send >/dev/null 2>&1; then
                    omarchy-notification-send -r 8471 -t 8000 -u normal \
                      "$id removed from your selection" \
                      "$queued app(s) still selected. Click here to review and rebuild." \
                      --exec nixarchy-plugin nixarchy.rebuild || true
                  fi
                  echo "disabled $id in $file ($queued still enabled)"
                  echo "it stays installed until 'nixarchy-apply' rebuilds"
                '';
              })

              # An interactive picker over what is currently selected, for the
              # Remove > Package row. Upstream offers a fuzzy picker over installed
              # pacman packages; this is the same shape over the app selection.
              #
              # All four kinds the pickers can write, because "Remove" that
              # only sees some of them is a menu row that lies (#494, #522): curated
              # apps (`id.enable` lines), extra packages (`#@pkg` markers from
              # nixarchy-pkg-add), options (`#@opt` markers from the Search
              # picker's add_option) and drafts (`#@draft` markers from
              # nixarchy-pkg-new).
              (pkgs.writeShellApplication {
                name = "nixarchy-app-remove";
                runtimeInputs = [
                  pkgs.gnugrep
                  pkgs.gnused
                  pkgs.coreutils
                  pkgs.fzf
                ];
                text = ''
                  file="''${XDG_CONFIG_HOME:-$HOME/.config}/nixarchy/apps.nix"
                  [ -f "$file" ] || { echo "no $file" >&2; exit 1; }

                  # `|| continue`, not `&&`: this script runs under set -e, and a
                  # failing AND-list on a blank line would end it mid-collect.
                  entries=()
                  default_on="${lib.concatStringsSep " " defaultOnIds}"
                  while IFS= read -r name; do
                    [ -n "$name" ] || continue
                    case " $default_on " in *" $name "*) continue ;; esac
                    entries+=("app"$'\t'"$name")
                  done < <(
                    grep -oE "^[[:space:]]*(programs\.nixarchy\.apps\.)?[a-z0-9_-]+\.enable[[:space:]]*=[[:space:]]*true" "$file" \
                      | sed -E 's/^[[:space:]]*(programs\.nixarchy\.apps\.)?//; s/\.enable.*//'
                  )
                  for id in ${lib.concatStringsSep " " defaultOnIds}; do
                    grep -qE "^[[:space:]]*(programs\.nixarchy\.apps\.)?$id\.enable[[:space:]]*=[[:space:]]*false([[:space:]]*;|[[:space:]]*\$)" "$file" && continue
                    entries+=("app"$'\t'"$id")
                  done
                  while IFS= read -r name; do
                    [ -n "$name" ] || continue
                    entries+=("pkg"$'\t'"$name")
                  done < <(grep -oE '#@pkg(-other)? [A-Za-z0-9_.-]+$' "$file" | sed -E 's/^#@pkg(-other)? //')
                  while IFS= read -r name; do
                    [ -n "$name" ] || continue
                    entries+=("opt"$'\t'"$name")
                  done < <(grep -o '#@opt .*' "$file" | sed 's/^#@opt //' | sort -u)
                  while IFS= read -r name; do
                    [ -n "$name" ] || continue
                    entries+=("draft"$'\t'"$name")
                  done < <(grep -oE '#@draft [A-Za-z0-9_.-]+$' "$file" | sed 's/^#@draft //')

                  if [ ''${#entries[@]} -eq 0 ]; then
                    echo "Nothing is selected. Install > Package lists what is available."
                    exit 0
                  fi

                  # The preview shows the line that would go, so what "remove"
                  # means for each entry is visible before it happens.
                  chosen=$(printf '%s\n' "''${entries[@]}" | fzf --multi \
                    --delimiter='\t' \
                    --prompt="remove > " \
                    --header="tab to select several, enter to confirm" \
                    --preview "grep -F -- {2} '$file' | grep -F -e '.enable' -e '#@'" \
                    --preview-window='down,3,wrap') || exit 0
                  [ -n "$chosen" ] || exit 0

                  # Packages and options are batched: one backup, one parse check,
                  # one notification per kind rather than per line.
                  pkgsel=()
                  optsel=()
                  draftsel=()
                  # A writer refused with 75 because another write holds the lock:
                  # say which steps already went through, then stop with 75.
                  ran=()
                  run_step() {
                    local rc=0
                    "$@" || rc=$?
                    if [ "$rc" -eq 75 ]; then
                      echo "nixarchy-app-remove: $1 was refused; removed so far: ''${ran[*]:-nothing}" >&2
                      exit 75
                    fi
                    [ "$rc" -eq 0 ] || exit "$rc"
                    ran+=("$*")
                  }
                  while IFS=$'\t' read -r kind name; do
                    [ -n "$name" ] || continue
                    case "$kind" in
                      app) run_step nixarchy-app-disable "$name" ;;
                      pkg) pkgsel+=("$name") ;;
                      opt) optsel+=("$name") ;;
                      draft) draftsel+=("$name") ;;
                    esac
                  done <<< "$chosen"
                  [ ''${#pkgsel[@]} -eq 0 ] || run_step nixarchy-pkg-remove "''${pkgsel[@]}"
                  [ ''${#optsel[@]} -eq 0 ] || run_step nixarchy-opt-remove "''${optsel[@]}"
                  [ ''${#draftsel[@]} -eq 0 ] || run_step nixarchy-pkg-undraft "''${draftsel[@]}"

                  echo
                  echo "Run 'nixarchy-apply' to rebuild without them."
                '';
              })

              # The inverse of nixarchy-pkg-add. It deletes only lines carrying the
              # `#@pkg` marker -- the marker is the writer's claim of ownership --
              # and never reformats anything else: the file is the user's. The
              # systemPackages block stays even when its last marked line goes,
              # because the user may have put their own, unmarked lines in it, and
              # an empty list evaluates fine.
              (pkgs.writeShellApplication {
                name = "nixarchy-pkg-remove";
                runtimeInputs = [
                  pkgs.coreutils
                  pkgs.gnugrep
                  pkgs.gnused
                  pkgs.fzf
                  config.nix.package
                  cfg.package # omarchy-notification-send
                  pkgs.util-linux # flock
                ];
                text = ''
                  ${writerLock}
                  file="''${XDG_CONFIG_HOME:-$HOME/.config}/nixarchy/apps.nix"
                  homeScope=${if config.home-manager.useGlobalPkgs then "1" else "0"}
                  if [ "''${1:-}" = --home ]; then
                    [ "$homeScope" = 1 ] || { echo "user-scope packages need home-manager.useGlobalPkgs = true" >&2; exit 1; }
                    file="''${XDG_CONFIG_HOME:-$HOME/.config}/nixarchy/home.nix"
                    shift
                    [ -f "$file" ] || { echo "no home.nix -- log in again to have it created" >&2; exit 1; }
                  fi
                  [ -f "$file" ] || { echo "no $file" >&2; exit 1; }

                  if [ $# -eq 0 ]; then
                    mapfile -t attrs < <(grep -oE '#@pkg(-other)? [A-Za-z0-9_.-]+$' "$file" | sed -E 's/^#@pkg(-other)? //')
                    if [ ''${#attrs[@]} -eq 0 ]; then
                      echo "No extra packages are selected. 'nixarchy pkg add' or the Search picker adds one."
                      exit 0
                    fi
                    chosen=$(printf '%s\n' "''${attrs[@]}" | fzf --multi \
                      --prompt="remove pkg > " \
                      --header="tab to select several, enter to confirm") || exit 0
                    [ -n "$chosen" ] || exit 0
                    mapfile -t picked <<< "$chosen"
                    set -- "''${picked[@]}"
                  fi

                  # Reverted as a unit if anything goes wrong, exactly as the
                  # writer's edits are: the file is the user's own NixOS module.
                  # The picker above is unlocked; the file is read again under the lock.
                  backup=""
                  trap 'nx_unlock; rm -f "$backup"' EXIT
                  nx_lock
                  mkdir -p "$nx_state"
                  backup=$(mktemp -p "$nx_state")
                  cp "$file" "$backup"
                  restore() {
                    local t
                    t=$(mktemp -p "$nx_state") && cp "$backup" "$t" && nx_put "$t" "$file"
                  }

                  removed=()
                  for attr in "$@"; do
                    # Same alphabet nixarchy-pkg-add accepts. Anything else would
                    # reach the sed address below as a pattern, not a name.
                    case "$attr" in
                      "" | -* | .* | *..* | *[!A-Za-z0-9_.-]*)
                        restore
                        echo "'$attr' is not a nixpkgs attribute name." >&2
                        exit 1
                        ;;
                    esac
                    # Anchored exactly as the delete below is: a prefix match here
                    # reported "removed rip" while ripgrep's line stayed. Either
                    # marker, because --stable/--unstable rows are packages too.
                    re="#@pkg(-other)? ''${attr//./\\.}\$"
                    if ! grep -qE -- "$re" "$file"; then
                      restore
                      echo "nixarchy: no package '$attr' in $file. Nothing was changed." >&2
                      exit 1
                    fi
                    # Exactly the marked line nixarchy-pkg-add wrote, wherever the
                    # user has moved it to.
                    nx_sed "$file" -E -e "\|$re|d"
                    removed+=("$attr")
                  done

                  [ ''${#removed[@]} -gt 0 ] || exit 0

                  if ! nix-instantiate --parse "$file" >/dev/null 2>&1; then
                    restore
                    echo "nixarchy: that would have left $file unparseable. Nothing was changed." >&2
                    exit 1
                  fi

                  count=$(grep -cE '#@pkg(-other)? ' "$file" || true)
                  nx_unlock
                  if command -v omarchy-notification-send >/dev/null 2>&1; then
                    omarchy-notification-send -r 8471 -t 8000 -u normal \
                      "''${removed[*]} removed from your selection" \
                      "$count extra package(s) still selected. Click here to review and rebuild." \
                      --exec nixarchy-plugin nixarchy.rebuild || true
                  fi
                  for attr in "''${removed[@]}"; do
                    echo "removed $attr from $file"
                  done
                  echo "it stays installed until 'nixarchy-apply' rebuilds"
                '';
              })

              # The inverse of the apps.nix line `nixarchy pkg new` wrote, and
              # deliberately NOT of its draft file: deleting
              # ~/.config/nixarchy/packages/<name>.nix, or the copy
              # nixarchy-apply put in the flake, is an edit to a tree the user
              # owns, not this tool's call -- so this drops the marked line and
              # prints where the draft file still is. The `#@draft` marker
              # survives the user uncommenting the line (the same property
              # `#@opt` has), so the commented and the live form are both
              # removable, by the same sed.
              (pkgs.writeShellApplication {
                name = "nixarchy-pkg-undraft";
                runtimeInputs = [
                  pkgs.coreutils
                  pkgs.gnugrep
                  pkgs.gnused
                  pkgs.fzf
                  config.nix.package
                  cfg.package # omarchy-notification-send
                  pkgs.util-linux # flock
                ];
                text = ''
                  ${writerLock}
                  file="''${XDG_CONFIG_HOME:-$HOME/.config}/nixarchy/apps.nix"
                  [ -f "$file" ] || { echo "no $file" >&2; exit 1; }

                  list_drafts() {
                    grep -oE '#@draft [A-Za-z0-9_.-]+$' "$file" | sed 's/^#@draft //'
                  }

                  if [ $# -eq 0 ]; then
                    mapfile -t names < <(list_drafts)
                    if [ ''${#names[@]} -eq 0 ]; then
                      echo "No drafts are in $file. 'nixarchy pkg new <url>' drafts one."
                      exit 0
                    fi
                    chosen=$(printf '%s\n' "''${names[@]}" | fzf --multi \
                      --prompt="remove draft > " \
                      --header="tab to select several, enter to confirm" \
                      --preview "grep -F -- '#@draft '{} '$file'" \
                      --preview-window='down,3,wrap') || exit 0
                    [ -n "$chosen" ] || exit 0
                    mapfile -t picked <<< "$chosen"
                    set -- "''${picked[@]}"
                  fi

                  # Reverted as a unit if anything goes wrong, exactly as
                  # nixarchy-pkg-remove's edits are: the file is the user's own
                  # NixOS module.
                  # The picker above is unlocked; the file is read again under the lock.
                  backup=""
                  trap 'nx_unlock; rm -f "$backup"' EXIT
                  nx_lock
                  mkdir -p "$nx_state"
                  backup=$(mktemp -p "$nx_state")
                  cp "$file" "$backup"
                  restore() {
                    local t
                    t=$(mktemp -p "$nx_state") && cp "$backup" "$t" && nx_put "$t" "$file"
                  }

                  removed=()
                  for name in "$@"; do
                    # Same alphabet nixarchy-pkg-new accepts. Anything else would
                    # reach the sed address below as a pattern, not a name.
                    case "$name" in
                      "" | -* | .* | *..* | *[!A-Za-z0-9_.-]*)
                        restore
                        echo "'$name' is not a draft name." >&2
                        exit 1
                        ;;
                    esac
                    # Exact string, not a substring: `#@draft foo` must not
                    # answer for `#@draft foobar`.
                    if ! list_drafts | grep -qFx -- "$name"; then
                      restore
                      echo "nixarchy: no draft '$name' in $file. Nothing was changed." >&2
                      echo "'nixarchy pkg remove' takes out a #@pkg line instead." >&2
                      exit 1
                    fi
                    # The marked line wherever the user moved it, commented or
                    # uncommented. Dots escaped: the name lands in a sed address.
                    nx_sed "$file" -e "/#@draft ''${name//./\\.}\$/d"
                    removed+=("$name")
                  done

                  [ ''${#removed[@]} -gt 0 ] || exit 0

                  if ! nix-instantiate --parse "$file" >/dev/null 2>&1; then
                    restore
                    echo "nixarchy: that would have left $file unparseable. Nothing was changed." >&2
                    exit 1
                  fi

                  nx_unlock
                  if command -v omarchy-notification-send >/dev/null 2>&1; then
                    omarchy-notification-send -r 8471 -t 8000 -u normal \
                      "''${removed[*]} removed from your selection" \
                      "The draft file itself is kept. Click here to review and rebuild." \
                      --exec nixarchy-plugin nixarchy.rebuild || true
                  fi
                  pkgdir="''${XDG_CONFIG_HOME:-$HOME/.config}/nixarchy/packages"
                  for name in "''${removed[@]}"; do
                    echo "removed $name from $file"
                    [ ! -e "$pkgdir/$name.nix" ] || \
                      echo "the draft file is yours and stays at $pkgdir/$name.nix"
                  done
                  echo "a draft that was live stays installed until 'nixarchy-apply' rebuilds"
                '';
              })

              # Removes an option the Search picker wrote (#522). What "remove"
              # means here follows nixarchy-channel's rule -- only lines this
              # project wrote get rewritten -- and the `#@opt` marker is the claim
              # of authorship:
              #
              #   - a value the picker set, or a scaffold the user uncommented and
              #     filled in while keeping the marker, is ONE marked line: that
              #     line goes, and nothing around it. The picker's preview shows
              #     the line first, so a filled-in scaffold is deleted with the
              #     current value in view, not behind the user's back.
              #   - an UNTOUCHED scaffold -- still commented, value never filled
              #     in -- takes its doc-comment block with it: add_option wrote
              #     blank line, comments and marker line as one unit, and the
              #     comments mean nothing without the line they explain.
              #   - a line the user stripped the marker from is invisible here,
              #     which is the marker working as intended: removing it is how
              #     an adopted line is kept out of this tool's reach.
              #
              # In both cases the one blank line add_option put above the unit
              # goes too, so removing is byte-for-byte the inverse of adding --
              # checks.options holds it to exactly that.
              (pkgs.writeShellApplication {
                name = "nixarchy-opt-remove";
                runtimeInputs = [
                  pkgs.coreutils
                  pkgs.gnugrep
                  pkgs.gnused
                  pkgs.gawk
                  pkgs.fzf
                  config.nix.package
                  cfg.package # omarchy-notification-send
                  pkgs.util-linux # flock
                ];
                text = ''
                  ${writerLock}
                  file="''${XDG_CONFIG_HOME:-$HOME/.config}/nixarchy/apps.nix"
                  homeScope=${if config.home-manager.useGlobalPkgs then "1" else "0"}
                  if [ "''${1:-}" = --home ]; then
                    [ "$homeScope" = 1 ] || { echo "user-scope packages need home-manager.useGlobalPkgs = true" >&2; exit 1; }
                    file="''${XDG_CONFIG_HOME:-$HOME/.config}/nixarchy/home.nix"
                    shift
                    [ -f "$file" ] || { echo "no home.nix -- log in again to have it created" >&2; exit 1; }
                  fi
                  [ -f "$file" ] || { echo "no $file" >&2; exit 1; }

                  if [ $# -eq 0 ]; then
                    mapfile -t paths < <(grep -o '#@opt .*' "$file" | sed 's/^#@opt //' | sort -u)
                    if [ ''${#paths[@]} -eq 0 ]; then
                      echo "No options from the picker are in $file. The Search picker adds one."
                      exit 0
                    fi
                    chosen=$(printf '%s\n' "''${paths[@]}" | fzf --multi \
                      --prompt="remove opt > " \
                      --header="tab to select several, enter to confirm" \
                      --preview "grep -F -- '#@opt '{} '$file'" \
                      --preview-window='down,3,wrap') || exit 0
                    [ -n "$chosen" ] || exit 0
                    mapfile -t picked <<< "$chosen"
                    set -- "''${picked[@]}"
                  fi

                  # The picker above is unlocked; the file is read again under the lock.
                  backup=""
                  trap 'nx_unlock; rm -f "$backup"' EXIT
                  nx_lock
                  mkdir -p "$nx_state"
                  backup=$(mktemp -p "$nx_state")
                  cp "$file" "$backup"
                  restore() {
                    local t
                    t=$(mktemp -p "$nx_state") && cp "$backup" "$t" && nx_put "$t" "$file"
                  }

                  # String comparison throughout, never a regex: option paths
                  # carry dots, quotes and <name> placeholders, and a path read
                  # as a pattern would delete the wrong line quietly.
                  remove_one() {
                    path=$1
                    tmp=$(mktemp -p "$nx_state")
                    # `if !` rather than checking $? after: this script runs under
                    # set -e, and a bare failing awk would abort before the caller
                    # could restore the backup.
                    if ! awk -v path="$path" '
                      { line[NR] = $0 }
                      END {
                        marker = "#@opt " path
                        target = 0
                        for (i = 1; i <= NR; i++) {
                          l = line[i]
                          if (length(l) >= length(marker) &&
                              substr(l, length(l) - length(marker) + 1) == marker) {
                            target = i; break
                          }
                        }
                        if (target == 0) exit 3
                        first = target
                        stripped = line[target]
                        sub(/^[ \t]*/, "", stripped)
                        if (stripped == "# " path " = ;  " marker) {
                          while (first > 1) {
                            prev = line[first - 1]
                            sub(/^[ \t]*/, "", prev)
                            if (substr(prev, 1, 1) == "#") first -= 1; else break
                          }
                        }
                        if (first > 1 && line[first - 1] == "") first -= 1
                        for (i = 1; i <= NR; i++)
                          if (i < first || i > target) print line[i]
                      }' "$file" > "$tmp"; then
                      rm -f "$tmp"
                      return 1
                    fi
                    nx_put "$tmp" "$file"
                  }

                  removed=()
                  for path in "$@"; do
                    if ! remove_one "$path"; then
                      restore
                      echo "nixarchy: no option '$path' in $file. Nothing was changed." >&2
                      exit 1
                    fi
                    removed+=("$path")
                  done

                  [ ''${#removed[@]} -gt 0 ] || exit 0

                  if ! nix-instantiate --parse "$file" >/dev/null 2>&1; then
                    restore
                    echo "nixarchy: that would have left $file unparseable. Nothing was changed." >&2
                    exit 1
                  fi

                  for path in "''${removed[@]}"; do
                    echo "removed $path from $file"
                  done
                  echo "a value that was live stays in effect until 'nixarchy-apply' rebuilds"
                '';
              })

              # Why: docs/internals/modules/apps.md#the-answer-to-i-want-a-package-the-menu-does-not-o
              (pkgs.writeShellApplication {
                name = "nixarchy-pkg-add";
                runtimeInputs = [
                  pkgs.coreutils
                  pkgs.gnugrep
                  pkgs.gnused
                  pkgs.gawk
                  pkgs.jq
                  pkgs.diffutils
                  config.nix.package
                  cfg.package # omarchy-notification-send
                  pkgs.util-linux # flock
                ];
                text = ''
                  ${writerLock}
                  file="''${XDG_CONFIG_HOME:-$HOME/.config}/nixarchy/apps.nix"
                  homeScope=${if config.home-manager.useGlobalPkgs then "1" else "0"}
                  scope=system
                  table=${appAttrTable}
                  nixpkgs=${pkgs.path}
                  # This generation's licence policy, baked in at build time: the
                  # script and the system it can queue packages for are the same
                  # generation, so this cannot go stale without the script itself
                  # being replaced.
                  allowunfree=${lib.boolToString (config.nixpkgs.config.allowUnfree or false)}
                  # A predicate is a function of the package, so this script cannot
                  # answer for it; it says so rather than predicting a refusal.
                  haspredicate=${lib.boolToString (config.nixpkgs.config ? allowUnfreePredicate)}

                  # The picker is reachable through the session PATH rather than
                  # runtimeInputs (same route nixarchy-apply takes to
                  # nixarchy-preview), so its absence must degrade to the usage
                  # text, not break the command.
                  can_pick() {
                    [ -z "''${NIXARCHY_IN_PICKER:-}" ] && [ -t 0 ] && [ -t 1 ] &&
                      command -v nixarchy-search >/dev/null 2>&1
                  }

                  other_added=false

                  # The file is a NixOS module, so the other channel's package
                  # set reaches it as a module argument. Add it to the header
                  # once, the same way ensure_block adds `pkgs`.
                  ensure_other_arg() {
                    sed -n '/^{/{p;q}' "$file" | grep -q 'pkgsOther' && return 0
                    if sed -n '/^{/{p;q}' "$file" | grep -q 'pkgs'; then
                      sed -i -E '0,/^\{([^}]*)\}:/s/^\{([^}]*)\}:/{ pkgsOther,\1}:/' "$file"
                    else
                      sed -i -E '0,/^\{[[:space:]]*\.\.\.[[:space:]]*\}:[[:space:]]*$/s//{ pkgsOther, ... }:/' "$file"
                    fi
                    if ! sed -n '/^{/{p;q}' "$file" | grep -q 'pkgsOther'; then
                      echo "nixarchy: could not add 'pkgsOther' to the first line of $target." >&2
                      echo "Change it by hand to:  { pkgs, pkgsOther, ... }:" >&2
                      restore
                      exit 1
                    fi
                  }

                  # ---- the other channel (#531) -------------------------
                  #
                  # `--stable` and `--unstable` name a CHANNEL, not a flag the
                  # tool interprets loosely: the machine follows one of them and
                  # this can only mean the other. Naming the one it is already
                  # on is refused rather than silently accepted, because the
                  # cost of getting it wrong is a whole duplicate closure for a
                  # package that was already there.
                  other=false
                  want_channel=""
                  # --dry-run answers #495: show the diff before touching the
                  # user's file. It costs nothing extra -- everything below
                  # already edits $file with $snapshot as the pre-edit copy, so
                  # dry-run's whole job is to diff those two and put $file back.
                  dry_run=false
                  while [ $# -gt 0 ]; do
                    case "$1" in
                      --home)     scope=home; shift ;;
                      --stable)   other=true; want_channel=stable;   shift ;;
                      --unstable) other=true; want_channel=unstable; shift ;;
                      --dry-run)  dry_run=true; shift ;;
                      --) shift; break ;;
                      -*) echo "nixarchy-pkg-add: unknown option '$1'" >&2; exit 1 ;;
                      *) break ;;
                    esac
                  done

                  if [ "$scope" = home ]; then
                    [ "$homeScope" = 1 ] || { echo "user-scope packages need home-manager.useGlobalPkgs = true" >&2; exit 1; }
                    file="''${XDG_CONFIG_HOME:-$HOME/.config}/nixarchy/home.nix"
                    [ -f "$file" ] || { echo "no home.nix -- log in again to have it created" >&2; exit 1; }
                  fi

                  if [ "$other" = true ]; then
                    # Which channel this machine follows, read the way
                    # nixarchy-channel and the doctor read it: from the URL,
                    # which is what an update resolves, not the lock, which is
                    # only where it last landed.
                    flakedir="''${NIXARCHY_FLAKE:-/etc/nixos}"
                    mine=custom
                    if [ -r "$flakedir/flake.nix" ]; then
                      u=$(sed -nE "s/^[[:space:]]*nixpkgs\.url[[:space:]]*=[[:space:]]*\"([^\"]+)\".*/\1/p" \
                        "$flakedir/flake.nix" | head -1)
                      case "$u" in
                        *nixos-unstable*) mine=unstable ;;
                        *nixos-[0-9][0-9].[0-9][0-9]*) mine=stable ;;
                      esac
                    fi

                    # "Could not tell" is NOT "a different channel", and the
                    # difference costs a whole duplicate closure. The regex
                    # above matches the shape this project generates
                    # (`nixpkgs.url` inside an `inputs` block); the equally
                    # valid flat form `inputs.nixpkgs.url = ...` does not match
                    # it, and neither does a flake somebody has reshaped.
                    #
                    # Said out loud rather than assumed either way: refusing
                    # would block a legitimate request on a flake this tool
                    # merely cannot parse, and staying silent is how somebody
                    # ends up with two copies of the channel they were already
                    # on and no idea why the disk filled.
                    if [ "$mine" = custom ]; then
                      echo "nixarchy: cannot tell which channel this machine follows from" >&2
                      echo "  $flakedir/flake.nix, so I cannot check that --$want_channel is" >&2
                      echo "  the OTHER one. If it is the channel you are already on, this" >&2
                      echo "  adds a second copy of it that shares nothing with the first." >&2
                      echo "  ''${dim:-}nixarchy channel   reports what this machine follows.''${off:-}" >&2
                      echo >&2
                    fi

                    if [ "$mine" = "$want_channel" ]; then
                      echo "nixarchy: this machine already follows $want_channel." >&2
                      echo "  --$want_channel asks for a SECOND copy of it, from a second" >&2
                      echo "  nixpkgs, sharing nothing with the one you have. Drop the" >&2
                      echo "  flag and the package comes from the channel you are on." >&2
                      exit 1
                    fi
                  fi

                  if [ $# -eq 0 ]; then
                    # No arguments is not a mistake to scold, it is "show me what
                    # there is" -- which is exactly what the picker answers (#492).
                    if [ "$scope" != home ] && can_pick; then
                      nx_unlock
                      exec nixarchy-search
                    fi
                    echo "usage: nixarchy-pkg-add [--home] [--stable|--unstable] [--dry-run] <nixpkgs-attribute>..." >&2
                    echo "  e.g. nixarchy-pkg-add ripgrep fd" >&2
                    if [ "$scope" != home ]; then
                      echo "  or run 'nixarchy-search' to browse everything" >&2
                    fi
                    echo >&2
                    echo "  --stable / --unstable take ONE package from the other" >&2
                    echo "  channel. The two share no store paths even at the same" >&2
                    echo "  version, so each one costs its whole closure." >&2
                    echo >&2
                    echo "  --dry-run shows the diff to $file without writing it." >&2
                    exit 1
                  fi

                  [ -f "$file" ] || { echo "no $file -- log in again to have it created" >&2; exit 1; }

                  # Every edit below is reverted as a unit if the result will not parse. The
                  # file is the user's own NixOS module; leaving it broken would take the whole
                  # system's evaluation down with it, not just this feature.
                  #
                  # The edits run on $work, a copy in the state directory; $file is that copy
                  # from here on and $target is the real file. The real file is written once,
                  # under the lock, and only if it is still what $snapshot copied.
                  mkdir -p "$nx_state"
                  target=$file
                  snapshot=""
                  work=""
                  # Global, so the EXIT trap still sees them (CLAUDE.md §5). exec skips the
                  # trap, so cleanup also runs before each exec below.
                  cleanup() { nx_unlock; rm -f "$snapshot" "$work" "$snapshot.err"; }
                  trap cleanup EXIT
                  snapshot=$(mktemp -p "$nx_state")
                  work=$(mktemp -p "$nx_state")
                  cp "$target" "$snapshot"
                  cp "$target" "$work"
                  file=$work
                  restore() { cp "$snapshot" "$file"; }

                  # The list this appends to does not exist in a freshly generated file: the
                  # template is all curated apps and nothing else. Create it once, in place,
                  # before the module's closing brace.
                  ensure_block() {
                    grep -q '#@pkgs-end' "$file" && return 0

                    list_attr=environment.systemPackages
                    [ "$scope" != home ] || list_attr=home.packages

                    # systemPackages needs `pkgs`, and the generated template takes `{ ... }:`.
                    if ! sed -n '/^{/{p;q}' "$file" | grep -q 'pkgs'; then
                      sed -i -E '0,/^\{[[:space:]]*\.\.\.[[:space:]]*\}:[[:space:]]*$/s//{ pkgs, ... }:/' "$file"
                    fi

                    tmp=$(mktemp)
                    awk -v list_attr="$list_attr" '
                      !ins && /^}[[:space:]]*$/ {
                        print "";
                        print "  # ── Extra packages ──────────────────────────────────────────────";
                        print "  # Plain nixpkgs attributes, added by nixarchy-pkg-add. These are";
                        print "  # not part of the curated app list above: the Omarchy menu does";
                        print "  # not offer them and will not remove them. The file stays yours --";
                        print "  # reformat and annotate freely, the tool only ever inserts one";
                        print "  # line before the end marker.";
                        print "  " list_attr " = with pkgs; [  #@pkgs-begin";
                        print "  ];  #@pkgs-end";
                        ins = 1;
                      }
                      { print }
                    ' "$file" > "$tmp"
                    mv "$tmp" "$file"

                    if ! grep -q '#@pkgs-end' "$file"; then
                      echo "nixarchy: could not find the closing '}' of $target." >&2
                      echo "Add this to it by hand, then run this again:" >&2
                      echo >&2
                      echo "  $list_attr = with pkgs; [  #@pkgs-begin" >&2
                      echo "  ];  #@pkgs-end" >&2
                      restore
                      exit 1
                    fi

                    if ! sed -n '/^{/{p;q}' "$file" | grep -q 'pkgs'; then
                      echo "nixarchy: $target does not take a 'pkgs' argument, so the list just" >&2
                      echo "added cannot refer to it. Change its first line to:  { pkgs, ... }:" >&2
                    fi
                  }

                  added=()
                  redirected=false
                  missed=()
                  unfree_hits=()
                  to_eval=()
                  report=()

                  # First pass: everything answerable without evaluating nixpkgs.
                  # What survives it goes into ONE evaluation below (#496) --
                  # loading nixpkgs is the cost, and it is the same load whether
                  # it answers for one attribute or ten, so a multi-select from
                  # the picker must not pay it per selection.
                  for attr in "$@"; do
                    case "$attr" in
                      "" | -* | .* | *..* | *[!A-Za-z0-9_.-]*)
                        echo "'$attr' is not a nixpkgs attribute name." >&2
                        exit 1
                        ;;
                    esac

                    # The curated list first. Typing `firefox` should get you the app, which is
                    # a NixOS module and brings policies and extensions with it, not a bare
                    # package in systemPackages that does none of that.
                    app=$(awk -F'\t' -v a="$attr" '$1 == a { print $2; exit }' "$table")
                    if [ -n "$app" ]; then
                      report+=("$attr"$'\t'"curated"$'\t'"an Omarchy app -- enable it that way:  nixarchy-app-enable $app")
                      redirected=true
                      continue
                    fi

                    if grep -qE "#@pkg(-other)? ''${attr//./\\.}\$" "$file"; then
                      report+=("$attr"$'\t'"present"$'\t'"already in $target")
                      continue
                    fi

                    to_eval+=("$attr")
                  done

                  # Resolved against the system's own nixpkgs rather than the flake registry,
                  # so the answer matches what a rebuild would actually build, and it works
                  # with no network. nix-instantiate rather than `nix eval`: no pure-eval mode
                  # to fight over an absolute store path, and no experimental flag to require.
                  # allowUnfree only so an unfree package reports as unfree instead of
                  # throwing here; nothing in this script decides your licence policy.
                  #
                  # Every name in one evaluation, each probed under tryEval: one
                  # evaluation that died on the first bad attribute would be worse
                  # than N evaluations, because a user adding five packages would
                  # learn about one typo (#496). The names travel as a JSON
                  # argument, not spliced into the expression.
                  declare -A evalinfo
                  if [ ''${#to_eval[@]} -gt 0 ]; then
                    names_json=$(printf '%s\n' "''${to_eval[@]}" | jq -R . | jq -sc .)
                    batch=$(nix-instantiate --eval --strict --json \
                      --argstr attrsJson "$names_json" --expr "
                      { attrsJson }:
                      let
                        p = import $nixpkgs { config.allowUnfree = true; };
                        probe = a:
                          let
                            path = p.lib.splitString \".\" a;
                            q = p.lib.attrByPath path null p;
                            # tryEval does not catch a missing attribute, so a
                            # non-package (python3Packages) must never reach v.
                            isPkg = p.lib.isDerivation q;
                            ls = if (q.meta or { }) ? license then
                                   (if builtins.isList q.meta.license then q.meta.license else [ q.meta.license ])
                                 else [ ];
                            try = x: d: let r = builtins.tryEval x; in if r.success then r.value else d;
                            m = try (q.meta or { }) { };
                            v = {
                              inherit (q) name;
                              pname = q.pname or \"\";
                              description = q.meta.description or \"\";
                              unfree = !(builtins.all (l: if builtins.isAttrs l then (l.free or true) else true) ls);
                              broken = q.meta.broken or false;
                              insecure = builtins.isAttrs m && (try ((m.insecure or false) == true) false || try (let kv = m.knownVulnerabilities or null; in builtins.isList kv && kv != [ ]) false);
                            };
                            r = builtins.tryEval
                              (if isPkg
                               then { ok = true; } // builtins.deepSeq v v
                               else { ok = false; });
                          in if r.success then r.value else { ok = false; };
                      in builtins.listToAttrs
                        (map (a: { name = a; value = probe a; }) (builtins.fromJSON attrsJson))" \
                      2>"$snapshot.err") || {
                      # Not "no match" for every name: an evaluation that failed
                      # outright is a different answer, and the reason matters.
                      restore
                      echo "nixarchy: could not evaluate nixpkgs to check these names:" >&2
                      tail -5 "$snapshot.err" >&2
                      exit 1
                    }
                    for attr in "''${to_eval[@]}"; do
                      evalinfo[$attr]=$(jq -c --arg a "$attr" '.[$a] // { ok: false }' <<<"$batch")
                    done
                  fi

                  for attr in "''${to_eval[@]}"; do
                    info=''${evalinfo[$attr]}
                    if [ "$(jq -r .ok <<<"$info")" != true ]; then
                      # A name that does not resolve is a typo more often than a
                      # missing package, and the fuzzy index exists for typos: open
                      # the picker on the query instead of handing back homework
                      # (#492). Collected here, acted on after the loop, so one
                      # bad name does not sink the rest of the batch (#496).
                      missed+=("$attr")
                      report+=("$attr"$'\t'"no match"$'\t'"nixpkgs has no attribute by that name")
                      continue
                    fi

                    ensure_block

                    if [ "$other" = true ]; then
                      # From the other channel (#531). A distinct marker, not a
                      # variant of `#@pkg`: nixarchy-pkg-remove, the Search
                      # picker and the doctor all read these markers, and a row
                      # that costs a whole extra closure should not be
                      # indistinguishable from one that costs nothing.
                      ensure_other_arg
                      sed -i "/#@pkgs-end/i\\    pkgsOther.$attr  #@pkg-other $attr" "$file"
                      if ! grep -q "#@pkg-other $attr\$" "$file"; then
                        restore
                        echo "nixarchy: failed to write $attr into $target. Nothing was changed." >&2
                        exit 1
                      fi
                      other_added=true
                      added+=("$attr")
                      report+=("$attr"$'\t'"added"$'\t'"from the $want_channel channel -- it brings its own closure; the two channels share no store paths")
                      continue
                    fi

                    sed -i "/#@pkgs-end/i\\    $attr  #@pkg $attr" "$file"

                    # sed reports success when its address matches nothing, which would leave
                    # this reporting a package it never wrote. Check the line is really there.
                    if ! grep -q "#@pkg $attr\$" "$file"; then
                      restore
                      echo "nixarchy: failed to write $attr into $target. Nothing was changed." >&2
                      exit 1
                    fi
                    added+=("$attr")

                    flags=""
                    if [ "$(jq -r .unfree <<<"$info")" = true ]; then
                      if [ "$allowunfree" = true ]; then
                        flags=" [unfree -- fine here, this machine allows it]"
                      elif [ "$haspredicate" = true ]; then
                        flags=" [unfree -- allowed only if your allowUnfreePredicate accepts it]"
                      else
                        # The minority case (#497): allowUnfree defaults on, so
                        # reaching this line means somebody turned it off on
                        # purpose. Collect the pname (what allowUnfreePredicate
                        # matches on), and offer the narrow grant after the loop.
                        flags=" [unfree -- allowUnfree = false here, the rebuild will refuse it]"
                        pn=$(jq -r '.pname // ""' <<<"$info")
                        unfree_hits+=("''${pn:-$attr}")
                      fi
                    fi
                    if [ "$(jq -r .broken <<<"$info")" = true ]; then
                      flags="$flags [broken in nixpkgs -- expect the build to fail]"
                    fi
                    if [ "$(jq -r .insecure <<<"$info")" = true ]; then flags="$flags [insecure in nixpkgs -- the rebuild will refuse it unless you permit it]"; fi
                    report+=("$attr"$'\t'"added"$'\t'"$(jq -r .name <<<"$info") -- $(jq -r '.description // ""' <<<"$info")$flags")
                  done

                  # One report for the whole batch, one row per name asked for
                  # (#496): every outcome side by side, so a typo among five good
                  # names is visible without costing the other four.
                  printf '%s\n' "''${report[@]}" |
                    awk -F'\t' '{ printf "  %-28s %-9s %s\n", $1, $2, $3 }'

                  # Names that resolved nowhere, with a picker available: hand them
                  # to it, pre-filtered, so a typo becomes a fuzzy match. exec, so
                  # this only runs once everything above is committed or reverted.
                  # Without a picker (no tty, or this run IS the picker's writer,
                  # where a miss is an index bug -- #492), the guidance is printed
                  # instead and the exit code says something failed; whatever did
                  # resolve is already committed above.
                  open_missed() {
                    [ ''${#missed[@]} -gt 0 ] || return 0
                    if [ "$scope" = home ] || ! can_pick; then
                      echo "nixpkgs has no package matching: ''${missed[*]}" >&2
                      echo >&2
                      if [ "$scope" != home ]; then
                        echo "Search for the right name:" >&2
                        echo "  nixarchy-search ''${missed[*]}" >&2
                      fi
                      echo >&2
                      echo "If nixpkgs genuinely does not have it, draft a package from its source:" >&2
                      echo "  nixarchy pkg new <url>" >&2
                      exit 1
                    fi
                    echo "no exact match for ''${missed[*]} -- opening the picker on it"
                    # Said here, before exec, because the picker itself cannot:
                    # its miss is fzf exiting empty, and no script runs after
                    # that. This is the one moment a user has proved nixpkgs
                    # lacks a name, so the way onward is named now (#581).
                    echo "  (if nothing there matches either, nixpkgs may not have it --"
                    echo "   'nixarchy pkg new <url>' drafts a package from its source)"
                    cleanup
                    exec nixarchy-search "''${missed[@]}"
                  }

                  if [ ''${#added[@]} -eq 0 ]; then
                    open_missed
                    [ "$redirected" = false ] || exit 1
                    exit 0
                  fi

                  # The narrow grant (#497): a commented allowUnfreePredicate
                  # naming just these packages, in the user's own file, rather
                  # than advice to flip the global flag. Commented, because
                  # changing licence policy is the user's line to uncomment.
                  # Runs before the parse check so one validation covers it.
                  offer_unfree_grant() {
                    [ ''${#unfree_hits[@]} -gt 0 ] || return 0
                    if [ "$scope" = home ]; then
                      echo "this package is unfree; allow it in the system configuration (programs.nixarchy.allowUnfree, or an allowUnfreePredicate in ~/.config/nixarchy/apps.nix), then apply" >&2
                      return 0
                    fi

                    if grep -q '#@unfree-allow' "$file"; then
                      # A grant already exists (ours, by its marker): grow its
                      # list in place rather than scaffold a second predicate --
                      # nixpkgs.config is a plain attrset, and two definitions of
                      # one key do not merge.
                      for pn in "''${unfree_hits[@]}"; do
                        grep -q "\"$pn\"" "$file" ||
                          sed -i "/#@unfree-allow/s/ \];/ \"$pn\" ];/" "$file"
                        if ! grep -q "\"$pn\"" "$file"; then
                          echo "  add \"$pn\" to the allowUnfreePredicate list already in $target"
                        fi
                      done
                      return 0
                    fi

                    if [ -t 0 ]; then
                      printf 'Scaffold a commented allowUnfreePredicate for %s into %s? [Y/n] ' \
                        "''${unfree_hits[*]}" "$target"
                      read -r reply || reply=n
                      case "$reply" in
                        [nN]*)
                          echo "  then allow it yourself, or set programs.nixarchy.allowUnfree = true"
                          return 0
                          ;;
                      esac
                    fi

                    names=""
                    for pn in "''${unfree_hits[@]}"; do names="$names\"$pn\" "; done
                    # printf rather than a multi-line literal: a raw
                    # newline-in-string here would lower the whole nix
                    # indented string's common indent and shift every
                    # line of the built script.
                    payload=$(printf '%s\n' \
                      "" \
                      "  # ''${unfree_hits[*]}: unfree, and this machine sets programs.nixarchy.allowUnfree" \
                      "  # = false. Uncomment the line below to allow JUST the packages named -- the" \
                      "  # narrow grant -- rather than flipping the global switch:" \
                      "  # nixpkgs.config.allowUnfreePredicate = pkg: builtins.elem (pkgs.lib.getName pkg) [ $names];  #@unfree-allow")

                    tmp=$(mktemp)
                    awk -v payload="$payload" '
                      { print }
                      !done && /#@pkgs-end/ { print payload; done = 1 }
                    ' "$file" > "$tmp"
                    mv "$tmp" "$file"

                    if grep -q '#@unfree-allow' "$file"; then
                      echo "  scaffolded a commented allowUnfreePredicate in $target -- uncomment it to allow just ''${unfree_hits[*]}"
                    else
                      restore
                      echo "nixarchy: failed to write the allowUnfreePredicate scaffold. Nothing was changed." >&2
                      exit 1
                    fi
                  }
                  offer_unfree_grant

                  if ! nix-instantiate --parse "$file" >/dev/null 2>&1; then
                    restore
                    echo "nixarchy: that would have left $target unparseable. Nothing was changed." >&2
                    exit 1
                  fi

                  # $file has been a work copy edited in place all along, with $snapshot as
                  # the pre-edit copy every restore above already relies on --
                  # so the diff nobody has seen yet is just the two of them,
                  # compared now that the result is known to parse.
                  #
                  # NIXARCHY_IN_PICKER means fzf already collected a yes a
                  # moment ago; asking again here would be a second prompt for
                  # the same choice. can_pick's own guard is why: a menu pick
                  # runs with no terminal attached at all, where a prompt would
                  # not double-ask, it would hang.
                  interactive() {
                    [ -z "''${NIXARCHY_IN_PICKER:-}" ] && [ -t 0 ] && [ -t 1 ]
                  }

                  if [ "$dry_run" = true ] || interactive; then
                    echo "-- $target --"
                    diff -u --label "$target (before)" --label "$target (after)" "$snapshot" "$file" || true
                    echo
                  fi

                  if [ "$dry_run" = true ]; then
                    restore
                    echo "dry run: nothing written to $target"
                    exit 0
                  fi

                  if interactive; then
                    printf 'Write this to %s? [Y/n] ' "$target"
                    read -r reply || reply=n
                    case "$reply" in
                      [nN]*)
                        restore
                        echo "Nothing changed."
                        exit 0
                        ;;
                    esac
                  fi

                  # The one write to the real file. nx_put consumes $work, so nothing
                  # below reads $file.
                  nx_lock
                  nx_commit "$snapshot" "$file" "$target" pkg-add

                  count=$(grep -cE '#@pkg(-other)? ' "$target" || true)
                  nx_unlock

                  # A menu pick runs with no terminal attached, so stdout goes nowhere. Say it
                  # on the desktop instead, clickable, because a rebuild is what is still owed.
                  if command -v omarchy-notification-send >/dev/null 2>&1; then
                    omarchy-notification-send -r 8471 -t 8000 -u normal \
                      "''${added[*]} queued -- not installed yet" \
                      "$count extra package(s) selected. Click here, or Install > Apply changes, to review and rebuild." \
                      --exec nixarchy-plugin nixarchy.rebuild || true
                  fi

                  # The flake half, which this tool cannot do for you (#531).
                  #
                  # flake.nix is the user's, and adding an INPUT to it is a
                  # different act from adding a line to the selection file this
                  # tool owns -- nixarchy-channel's rule again: only lines this
                  # project wrote get rewritten. So this prints the two lines and
                  # lets the owner add them.
                  #
                  # Checked rather than always printed: somebody who wired it
                  # once should not be told again every time.
                  if [ "$other_added" = true ]; then
                    flakedir="''${NIXARCHY_FLAKE:-/etc/nixos}"
                    if ! grep -rqs 'otherChannel\.flake' "$flakedir"; then
                      echo
                      echo "One more step, in your own flake.nix -- this tool does not edit it:"
                      echo
                      echo "  inputs.nixpkgs-other.url ="
                      echo "    \"github:NixOS/nixpkgs/$( [ "$want_channel" = stable ] && echo nixos-${stableRelease} || echo nixos-unstable )\";"
                      echo
                      echo "and, in your host configuration:"
                      echo
                      echo "  programs.nixarchy.otherChannel.flake = inputs.nixpkgs-other;"
                      echo
                      echo "Until both are there the rebuild will stop and say so."
                    fi
                  fi

                  echo
                  echo "run 'nixarchy-apply' when you have picked everything you want"

                  # Last, because exec does not come back: anything that
                  # resolved is committed above before a typo's picker
                  # takes over the terminal.
                  open_missed
                '';
              })

              # `nixarchy pkg new <url>`: a draft derivation for software in no
              # repository (#581). The body lives in pkgs/pkg-new.sh, spliced
              # here the way flake.nix splices pkgs/doctor.sh, so a check can
              # run the raw file against stubs -- see tests/pkg-new.nix.
              (pkgs.writeShellApplication {
                name = "nixarchy-pkg-new";
                runtimeInputs = [
                  pkgs.coreutils
                  pkgs.gnugrep
                  pkgs.gnused
                  pkgs.gawk
                  pkgs.nix-init
                  # nix-init resolves GitHub URLs entirely on its own (proven
                  # under a PATH holding nothing else), but shells out for the
                  # rest of its fetchers; an undeclared command here reads as
                  # "cannot draft this", not "git is missing".
                  pkgs.git
                  config.nix.package
                  pkgs.util-linux # flock
                  cfg.package # omarchy-notification-send
                ];
                text = lib.replaceStrings [ "@nixpkgs@" "@writerLock@" ] [ "${pkgs.path}" writerLock ] (
                  builtins.readFile ../pkgs/pkg-new.sh
                );
              })

              # Why: docs/internals/modules/apps.md#search-everything-this-machine-could-install-and-r
              (pkgs.writeShellApplication {
                name = "nixarchy-search";
                runtimeInputs = [
                  pkgs.coreutils
                  pkgs.gnugrep
                  pkgs.gnused
                  pkgs.gawk
                  pkgs.jq
                  pkgs.fzf
                  pkgs.curl
                  config.nix.package
                  pkgs.util-linux # flock
                  cfg.package # omarchy-notification-send
                ];
                text = ''
                  ${writerLock}
                  file="''${XDG_CONFIG_HOME:-$HOME/.config}/nixarchy/apps.nix"
                  cache="''${XDG_CACHE_HOME:-$HOME/.cache}/nixarchy"
                  index="$cache/index.tsv"
                  stamp="$cache/stamp"

                  appindex=${appIndexTable}
                  apptable=${appAttrTable}
                  flatpakrows=${flatpakIndexRows}
                  pkgnewrow=${pkgNewIndexRow}
                  optionsjson=${optionsJsonPath}
                  nixpkgs=${pkgs.path}
                  walk=${./pkg-index.nix}
                  flakedir="''${NIXARCHY_FLAKE:-${cfg.flake}}"
                  # This generation's licence policy, baked in like the index is:
                  # both are replaced together with the system generation. A
                  # predicate may allow any given package, so it is not flagged.
                  allowunfree=${
                    lib.boolToString (
                      (config.nixpkgs.config.allowUnfree or false) || config.nixpkgs.config ? allowUnfreePredicate
                    )
                  }

                  # The writers this picker calls fall back TO the picker on a miss
                  # (#492). A row that then misses would recurse into a second
                  # picker; this says "you are already inside one", so they error
                  # instead -- an index row that does not resolve is an index bug.
                  export NIXARCHY_IN_PICKER=1

                  reindex=0
                  [ "''${1:-}" = "--reindex" ] && { reindex=1; shift; }

                  # One index, six tab-separated fields: kind, name, one-line summary,
                  # a kind-specific fourth (an option's type; a package's flags, e.g.
                  # "unfree broken curated:firefox"; empty otherwise), the preview
                  # text with its newlines escaped, and a package's version (empty
                  # otherwise). The preview is carried in the line rather than looked
                  # up on selection because fzf runs the preview
                  # command on every keystroke, and a jq pass over 19 MB of package
                  # metadata is not something to do sixty times a second.
                  build_index() {
                    mkdir -p "$cache"
                    tmp=$(mktemp)

                    # Curated apps first, so they sort above the raw nixpkgs attribute of the
                    # same name. Enabling `firefox` as an app gets you programs.firefox; adding
                    # it as a package does not.
                    awk -F'\t' -v OFS='\t' '{
                      note = ($4 == "" ? "" : "\\n\\n" $4)
                      foot = ($5 == "try" ? "\\n\\nctrl-t tries it now, without installing." : "")
                      print "app", $1, $2 " (" $3 ")", "",
                        "OMARCHY APP  " $1 "\\n\\n" $2 "\\n" $3 \
                        note "\\n\\nEnabling this writes a line in your app selection:\\n  " \
                        $1 ".enable = true;" foot, ""
                    }' "$appindex" > "$tmp"

                    # Empty when this system builds no manual, in which case the
                    # picker is packages and apps only rather than not working at all.
                    if [ -n "$optionsjson" ] && [ -f "$optionsjson" ]; then
                      jq -r '
                        def val(x):
                          if x == null then "(none)"
                          elif (x | type) == "object" then (x.text // (x | tostring))
                          else (x | tostring) end;
                        to_entries[] | .key as $k | .value as $v |
                        [ "opt", $k,
                          (($v.description // "") | gsub("[\n\t ]+"; " ") | .[0:110]),
                          ($v.type // ""),
                          ( "NIXOS OPTION  " + $k
                            + "\n\ntype:     " + ($v.type // "?")
                            + "\ndefault:  " + val($v.default)
                            + (if $v.example == null then "" else "\nexample:  " + val($v.example) end)
                            + "\n\n" + ($v.description // "(undocumented)")
                            + "\n\ndeclared in:\n  " + (($v.declarations // []) | join("\n  "))
                          ),
                          ""
                        ] | @tsv' "$optionsjson" >> "$tmp"
                    else
                      echo "  no option index: documentation.nixos.enable is off on this" >&2
                      echo "  system, so there is no options.json to read." >&2
                    fi

                    # The system's own nixpkgs, not the flake registry: an index that offers a
                    # package this machine cannot build is worse than no index. Slow enough to
                    # be worth saying so -- about a minute, once each time nixpkgs changes.
                    #
                    # Our own walk (modules/pkg-index.nix) rather than `nix search`:
                    # verified to produce the identical row set, and it carries the
                    # meta `nix search --json` does not -- homepage, licence, unfree,
                    # broken (#493).
                    echo "  indexing nixpkgs (this takes about a minute)..." >&2
                    if ! nix-instantiate --eval --strict --json \
                      --arg nixpkgs "$nixpkgs" "$walk" 2>"$cache/index-errors.log" |
                      jq -r '
                        .[] |
                        [ "pkg", .attr,
                          ( ((.description // "") | gsub("[\n\t ]+"; " ") | .[0:100])
                            + (if .unfree then "  [unfree]" else "" end)
                            + (if .broken then "  [broken]" else "" end)
                          ),
                          ( [ (if .unfree then "unfree" else empty end),
                              (if .broken then "broken" else empty end),
                              (if .insecure then "insecure" else empty end)
                            ] | join(" ")
                          ),
                          ( "NIXPKGS PACKAGE  " + .attr
                            + "\n\nversion:  " + (if .version == "" then "?" else .version end)
                            + "\nlicence:  " + (if .license == "" then "unknown" else .license end)
                            + (if .homepage == "" then "" else "\nhomepage: " + .homepage end)
                            + (if .broken then "\n\nMarked BROKEN in nixpkgs: expect the build to fail." else "" end)
                            + (if .insecure then "\n\nMarked INSECURE in nixpkgs." else "" end)
                            + "\n\n" + (if .description == "" then "(no description)" else .description end)
                            + "\n\nAdding this writes it into your app selection:\n  "
                            + "environment.systemPackages = with pkgs; [ " + .attr + " ];"
                            + "\n\nctrl-t tries it now, without installing."
                          ),
                          .version
                        ] | @tsv' >> "$tmp"; then
                      # Said, not swallowed: out of memory looked like the script
                      # simply stopping after "indexing nixpkgs".
                      rm -f "$tmp"
                      echo "  indexing nixpkgs failed; the end of $cache/index-errors.log:" >&2
                      tail -5 "$cache/index-errors.log" >&2
                      exit 1
                    fi

                    # A raw attribute that the curated list already covers deserves a
                    # warning on its row: picking the APP gets the module, policies
                    # and defaults; picking the package gets a bare binary. Baked in
                    # at build time -- the curated list is as per-generation as the
                    # index (#493).
                    tmp2=$(mktemp)
                    awk -F'\t' -v OFS='\t' '
                      NR == FNR { curated[$1] = $2; next }
                      $1 == "pkg" && ($2 in curated) {
                        $4 = ($4 == "" ? "" : $4 " ") "curated:" curated[$2]
                        $5 = $5 "\\n\\nCURATED: this name is on the app list as \047" curated[$2] "\047.\\nThe app row above sets programs." curated[$2] " -- the module, with policies\\nand defaults -- where this row would add only a bare package."
                      }
                      { print }
                    ' "$apptable" "$tmp" > "$tmp2"
                    mv "$tmp2" "$tmp"

                    # Curated flatpaks and the Flathub entry point. A plain cat:
                    # these rows are already in the index's six-field shape, and
                    # they are local, so building the index still needs no network.
                    cat "$flatpakrows" >> "$tmp"

                    # The tier below those: draft a package nixpkgs lacks (#581).
                    cat "$pkgnewrow" >> "$tmp"

                    mv "$tmp" "$index"
                    stamp_key > "$stamp"
                  }

                  # Keyed on what the index is built FROM, not on the system
                  # generation: every apply is a new generation, and reindexing
                  # an unchanged nixpkgs cost a minute on the next search.
                  stamp_key() {
                    printf '%s\n' "$nixpkgs" "$walk" "$optionsjson" "$appindex" "$apptable" "$flatpakrows" "$pkgnewrow"
                  }
                  index_stale() {
                    [ ! -s "$index" ] || [ "$(cat "$stamp" 2>/dev/null)" != "$(stamp_key)" ]
                  }

                  if [ "$reindex" = 1 ] || index_stale; then
                    echo "Building the search index. This happens when nixpkgs changes." >&2
                    build_index
                  fi

                  # Status, at picker start rather than in the cached index (#493):
                  # what is selected changes with every pick, the index once per
                  # generation. Two greps and one awk pass over the index -- no
                  # evaluation, and nothing per keystroke.
                  #
                  # "enabled" vs "queued" comes from the copy nixarchy-apply makes
                  # into the flake before rebuilding: a selection that has not
                  # reached the copy has not been built. Same host-dir logic as
                  # nixarchy-apply. An unreadable flake dir marks everything
                  # selected as queued, which is the honest claim for a machine
                  # that has never applied.
                  appsbase="$flakedir"
                  [ -d "$flakedir/hosts/$(uname -n)" ] && appsbase="$flakedir/hosts/$(uname -n)"

                  # Live (uncommented) marked lines only: kind<TAB>name per line.
                  mark_live() {
                    [ -r "$1" ] || return 0
                    sed -nE "s/^[[:space:]]*[^#[:space:]].*#@pkg ([A-Za-z0-9_.-]+)[[:space:]]*$/pkg\t\1/p" "$1"
                    sed -nE "/\.enable[[:space:]]*=[[:space:]]*false/! s/^[[:space:]]*[^#[:space:]].*#@ ([A-Za-z0-9_.-]+).*$/$2\t\1/p" "$1"
                  }

                  selected=$(mktemp)
                  applied=$(mktemp)
                  shown=$(mktemp)
                  trap 'rm -f "$selected" "$applied" "$shown"' EXIT

                  {
                    mark_live "$file" app
                    mark_live "''${file%/apps.nix}/services.nix" flatpak
                  } > "$selected" || true
                  {
                    mark_live "$appsbase/nixarchy/apps.nix" app
                    mark_live "$appsbase/nixarchy/services.nix" flatpak
                  } > "$applied" || true

                  awk -F'\t' -v OFS='\t' -v unfreeok="$allowunfree" '
                    FILENAME == ARGV[1] { sel[$0] = 1; next }
                    FILENAME == ARGV[2] { app[$0] = 1; next }
                    {
                      key = $1 "\t" $2
                      if (key in sel) {
                        st = (key in app) ? "enabled" : "queued"
                        note = (st == "enabled") \
                          ? "enabled -- selected, and nixarchy-apply has copied it into the flake" \
                          : "queued -- selected but not rebuilt; nixarchy-apply will install it"
                        $3 = "[" st "] " $3
                        $5 = $5 "\\n\\nstatus: " note
                      }
                      if ($1 == "pkg" && index($4, "unfree") && unfreeok != "true") {
                        $3 = $3 "  [disallowed]"
                        $5 = $5 "\\n\\nUNFREE, and this machine sets programs.nixarchy.allowUnfree = false:\\nthe rebuild will refuse it as it stands. nixarchy-pkg-add offers the\\nnarrow grant -- an allowUnfreePredicate naming just this package."
                      }
                      print
                    }
                  ' "$selected" "$applied" "$index" > "$shown"


                  # --expect makes fzf accept on ctrl-t as well as enter, and say which
                  # was pressed on the first output line. The previews on pkg and app
                  # rows document the key; the other two kinds have nothing to run.
                  picked=$(fzf --multi \
                    --delimiter='\t' --with-nth=1,2,3 --nth=2,3 \
                    --expect=ctrl-t \
                    --preview 'printf "%b\n" {5}' \
                    --preview-window='right,58%,wrap' \
                    --prompt='nixarchy > ' \
                    --header='enter to select · ctrl-t to try · tab for several · esc to cancel' \
                    --query="''${*:-}" < "$shown") || exit 0
                  key=$(printf '%s\n' "$picked" | head -n 1)
                  selection=$(printf '%s\n' "$picked" | tail -n +2)
                  [ -n "$selection" ] || exit 0

                  # Try, not queue: run it now, in this terminal, and write nothing.
                  # `nixarchy try` owns the how -- the pinned tree, the catalogue's
                  # binary field, unfree -- and refuses with a reason on an app that
                  # is really a NixOS module. Options and flatpaks have no package
                  # attribute to run, so the picker says so itself.
                  if [ "$key" = "ctrl-t" ]; then
                    while IFS=$'\t' read -r kind name _ _ _; do
                      [ -n "$kind" ] || continue
                      case "$kind" in
                        app | pkg) nixarchy try "$name" || true ;;
                        opt) echo "$name is a NixOS option -- there is nothing to run, so nothing to try" ;;
                        flatpak) echo "$name is a flatpak -- nothing to try; enable it and apply instead" ;;
                        new) echo "nothing to try yet -- picking this row asks for a source URL to draft from" ;;
                      esac
                    done <<< "$selection"
                    exit 0
                  fi

                  [ -f "$file" ] || { echo "no $file -- log in again to have it created" >&2; exit 1; }

                  # Each insert takes the lock itself and is checked and written alone;
                  # nothing is held between them, and the writers called below take
                  # their own.
                  trap 'nx_unlock; rm -f "$selected" "$applied" "$shown"' EXIT

                  changed=0
                  refused=0
                  scaffolded=0
                  written=0

                  # Options are written at the module's top level, before its closing brace.
                  # Nothing here parses Nix: the brace is found textually and the result is
                  # checked with nix-instantiate before anything is kept. Under the lock,
                  # one insert at a time: 0 written, 1 would not parse (file untouched),
                  # 2 the option is already there.
                  insert_line() {
                    local payload=$1 opt=$2 tmp
                    # nx_unlock clears a borrowed handshake; keep it for the next insert (#1789).
                    : "''${nx_borrowed:=''${NIXARCHY_LOCK_HELD:-0}}"
                    [ "$nx_borrowed" != 1 ] || export NIXARCHY_LOCK_HELD=1
                    nx_lock
                    if grep -q "#@opt $opt\$" "$file"; then
                      nx_unlock
                      return 2
                    fi
                    mkdir -p "$nx_state"
                    tmp=$(mktemp -p "$nx_state")
                    awk -v payload="$payload" '
                      !ins && /^}[[:space:]]*$/ { printf "%s", payload; ins = 1 }
                      { print }
                    ' "$file" > "$tmp"
                    if ! nix-instantiate --parse "$tmp" >/dev/null 2>&1; then
                      rm -f "$tmp"
                      nx_unlock
                      return 1
                    fi
                    nx_put "$tmp" "$file"
                    nx_unlock
                  }

                  # Says what insert_line's status means; returns 0 only when it wrote.
                  inserted() {
                    case "$1" in
                      0) return 0 ;;
                      2) echo "$2 is already in $file" ;;
                      *)
                        refused=1
                        echo "nixarchy: that would have left $file unparseable. Nothing was changed for $2." >&2
                        ;;
                    esac
                    return 1
                  }

                  # One option's default or example, structured, straight out of
                  # options.json -- not parsed back out of the index's preview
                  # text, which flattened it for display (#581). Both fields are
                  # rendered `{ _type: literalExpression, text: ... }` in modern
                  # options.json; a bare JSON value is the fallback shape. Empty
                  # when this system builds no manual, and every caller degrades
                  # to the pre-#581 behaviour on empty.
                  opt_field() {
                    [ -n "$optionsjson" ] && [ -f "$optionsjson" ] || return 0
                    jq -r --arg p "$1" --arg f "$2" \
                      '.[$p][$f]? // empty
                       | if type == "object" then (.text // tostring) else tojson end' \
                      "$optionsjson"
                  }

                  add_option() {
                    path=$1
                    type=$2

                    if grep -q "#@opt $path\$" "$file"; then
                      echo "$path is already in $file"
                      return 0
                    fi

                    value=""
                    case "$type" in
                      boolean)
                        value=$(printf 'true\nfalse\n' | fzf --height=6 --prompt="$path = ") || return 0
                        ;;
                      "one of "*)
                        value=$(printf '%s' "''${type#one of }" | grep -oE '"[^"]*"' |
                          fzf --height=12 --prompt="$path = ") || return 0
                        ;;
                      # Simple scalars: ask, with the default in sight (#581).
                      # /dev/tty, because stdin here is the picker's selection
                      # herestring. Empty input keeps the default by writing
                      # NOTHING -- a copied-out default is a line that reads as
                      # a choice and is not one. The patterns are anchored
                      # whole-string, so "list of string" and "null or path"
                      # fall through to the scaffold below, as they should:
                      # their values are not one prompted word.
                      "signed integer"* | "unsigned integer"* | *" bit unsigned integer"* | "positive integer"* | string | "string,"* | "string "* | path | "path,"* | "absolute path"*)
                        default=$(opt_field "$path" default || true)
                        default=''${default//$'\n'/ }
                        if ! read -r -p "$path [''${default:-no default}] = " value < /dev/tty; then
                          return 0
                        fi
                        if [ -z "$value" ]; then
                          echo "kept the default for $path -- nothing written"
                          return 0
                        fi
                        # A string or path needs Nix quotes; typing them is the
                        # sort of homework this prompt exists to remove. Already
                        # quoted input passes through untouched.
                        case "$type" in
                          string* | path* | "absolute path"*)
                            case "$value" in
                              \"*) ;;
                              *) value="\"''${value//\"/\\\"}\"" ;;
                            esac
                            ;;
                        esac
                        ;;
                    esac

                    if [ -n "$value" ]; then
                      status=0
                      insert_line "\n  $path = $value;  #@opt $path\n" "$path" || status=$?
                      if inserted "$status" "$path"; then
                        echo "set $path = $value"
                        changed=1
                        written=$((written + 1))
                      fi
                      return 0
                    fi

                    # Anything else. An option's value is arbitrary Nix -- a submodule, a
                    # function, a package, a list of them -- and a picker that pretended
                    # otherwise would write plausible-looking wrong configuration. So it writes
                    # what it does know, commented out, in the right file, and leaves the
                    # expression to you -- seeded with the option's own example (or its
                    # default, when there is no example) as a starting shape to edit,
                    # rather than a shape to invent (#581).
                    #
                    # The seed lines are COMMENTS above the marked line, and the marked
                    # line itself keeps the exact `# <path> = ;  #@opt <path>` bytes:
                    # nixarchy-opt-remove keys its walk up the comment block on that
                    # shape, which is what lets a scaffold leave byte for byte
                    # (checks.options asserts it, seed included).
                    seed=$(opt_field "$path" example || true)
                    seedsrc=example
                    if [ -z "$seed" ]; then
                      seed=$(opt_field "$path" default || true)
                      seedsrc=default
                    fi
                    {
                      printf '\n'
                      grep -P "^opt\t\Q$path\E\t" "$index" | head -1 |
                        cut -f5 | sed 's/\\n/\n/g' | sed 's/^/  # /'
                      if [ -n "$seed" ]; then
                        printf '  #\n'
                        printf "  # a starting shape, from the option's %s -- yours to edit:\n" "$seedsrc"
                        printf '%s\n' "$seed" | awk -v p="$path" 'NR == 1 { $0 = p " = " $0 } { print "  #   " $0 }'
                      fi
                      printf '  # %s = ;  #@opt %s\n' "$path" "$path"
                    } > "$cache/scaffold.$$"
                    status=0
                    insert_line "$(cat "$cache/scaffold.$$")
                  " "$path" || status=$?
                    rm -f "$cache/scaffold.$$"
                    if inserted "$status" "$path"; then
                      echo "scaffolded $path (commented out -- set the value and uncomment it)"
                      changed=1
                      written=$((written + 1))
                      scaffolded=$((scaffolded + 1))
                    fi
                  }

                  # Why: docs/internals/modules/apps.md#ask-flathub-org-directly
                  flathub_search() {
                    local query hits picked id line
                    # /dev/tty, because stdin here is the picker's selection --
                    # this function is called from inside `done <<< "$selection"`,
                    # which has already consumed it. Without this the read hits
                    # EOF, `|| return 0` fires, and the row that exists for
                    # "the other three sources have failed you" silently does
                    # NOTHING. It failed quietly, which is why it survived (#596).
                    read -r -p "Search Flathub for: " query < /dev/tty || return 0
                    [ -n "$query" ] || return 0

                    # --fail so an HTTP error is an error rather than an error page
                    # parsed as zero results, which is the failure that looks like
                    # "nothing matched" and sends someone hunting for a typo.
                    if ! hits=$(curl -sS --fail -m 20 \
                          -X POST https://flathub.org/api/v2/search \
                          -H 'Content-Type: application/json' \
                          -d "$(jq -nc --arg q "$query" '{query: $q, filters: []}')" 2>&1); then
                      echo "nixarchy: could not reach flathub.org." >&2
                      echo "  Searching Flathub needs a network; the other rows in this picker do not." >&2
                      return 1
                    fi

                    picked=$(printf '%s' "$hits" |
                      jq -r '.hits[]? | [.app_id, (.name // ""), ((.summary // "") | gsub("[\n\t]"; " "))] | @tsv' |
                      fzf --multi --with-nth=2.. --delimiter='\t' \
                          --prompt="flathub > " --height=80% \
                          --preview='echo {1}' --preview-window=down,3) || return 0
                    [ -n "$picked" ] || { echo "nothing on Flathub matched '$query'"; return 0; }

                    while IFS=$'\t' read -r id _ _; do
                      [ -n "$id" ] || continue
                      # In the catalogue? Then it has been checked, and the normal
                      # writer handles it.
                      if awk -F'\t' -v i="$id" '$1=="flatpak" && $2==i {found=1} END {exit !found}' "$index"; then
                        nixarchy-service-enable "$id" && changed=1
                        continue
                      fi
                      # Otherwise print it rather than write it. Nixarchy has not
                      # checked this app, and generating configuration for an id
                      # nobody has looked at is not a thing to do on someone's
                      # behalf.
                      line="  services.flatpak.packages = [ \"$id\" ];"
                      echo
                      echo "$id is not in nixarchy's catalogue, so nothing was written."
                      echo "Add this to ~/.config/nixarchy/advanced.nix yourself:"
                      echo
                      echo "$line"
                    done <<< "$picked"
                    echo
                    echo "then run 'nixarchy-apply'"
                  }

                  pkg_batch=()
                  while IFS=$'\t' read -r kind name _ type _; do
                    [ -n "$kind" ] || continue
                    case "$kind" in
                      app) nixarchy-app-enable "$name" && changed=1 ;;
                      # Collected, not dispatched one by one: pkg-add resolves its
                      # names in a single nixpkgs evaluation and sends a single
                      # notification, so a multi-select must arrive as one call
                      # to get one of each rather than N (#496).
                      pkg) pkg_batch+=("$name") ;;
                      opt) add_option "$name" "$type" ;;
                      # nixarchy-service-enable, not a flatpak-specific command:
                      # the rows live in services.nix and carry the same #@ markers,
                      # so the writer that already exists is the right one.
                      flatpak)
                        if [ "$name" = "flathub" ]; then
                          flathub_search
                        else
                          nixarchy-service-enable "$name" && changed=1
                        fi
                        ;;
                      # Software in no repository at all (#581). The binary, not
                      # `nixarchy pkg new`: the same session-PATH route every
                      # other writer in this case uses, without leaning on the
                      # dispatcher's routing. /dev/tty, because stdin here is
                      # the selection herestring and a bare read would eat the
                      # next picked row. `|| true`: a draft that fails to build
                      # is a reported outcome, not a reason to abort the loop.
                      # No changed=1 -- nixarchy-pkg-new validates its own write
                      # and prints its own guidance.
                      new)
                        if read -r -p "Source URL (e.g. https://github.com/someone/tool): " url < /dev/tty; then
                          [ -z "$url" ] || nixarchy-pkg-new "$url" || true
                        fi
                        ;;
                    esac
                  done <<< "$selection"

                  if [ ''${#pkg_batch[@]} -gt 0 ]; then
                    # Judged by the file, not the exit code: pkg-add exits
                    # nonzero when ANY name missed, and inside the picker a miss
                    # is an index bug -- but the names that did resolve are
                    # committed, and they still deserve the summary below.
                    pre=$(cksum < "$file")
                    nixarchy-pkg-add "''${pkg_batch[@]}" || true
                    [ "$pre" = "$(cksum < "$file")" ] || changed=1
                  fi

                  [ "$changed" = 1 ] || exit "$refused"

                  if [ "$scaffolded" -gt 0 ]; then
                    echo
                    echo "$scaffolded option(s) are commented out in $file. Edit them first:"
                    echo "  omarchy-launch-editor $file"
                  fi

                  # Only when this script wrote something itself: nixarchy-app-enable and
                  # nixarchy-pkg-add each print this line already, and saying it twice reads
                  # like two separate things happened.
                  if [ "$written" -gt 0 ]; then
                    echo
                    echo "run 'nixarchy-apply' when you have picked everything you want"
                  fi
                  [ "$refused" = 0 ]
                '';
              })

              # `nixarchy vm <subcommand>`. Its own file for the same reason as
              # secret.nix below: `checks.microvm-template` (#224) has to run
              # the real command. See pkgs/microvm.nix for what it does and why.
              (pkgs.callPackage ../pkgs/microvm.nix {
                inherit (inputs) self;
                sandboxSkillDir = "${cfg.tree}/default/agents/skills/microvm-sandbox";
                # The flake's own outputs: the runners `nix build github:...#microvm-<t>` resolves to (#2088).
                prebuilt = lib.genAttrs cfg.vm.prebuild (
                  t: inputs.self.packages.${pkgs.stdenv.hostPlatform.system}."microvm-${t}"
                );
                # What `NIXPKGS_ALLOW_UNFREE=1 nixarchy vm run` starts. A template that
                # probes for unfree packages gets a second runner: unfree allowed by the
                # checker, config.allowUnfree still false. The rest reuse the plain one,
                # which saves a whole NixOS evaluation each (#2387). Only on a host that
                # allows unfree itself, since it builds unfree packages (claude-code).
                prebuiltUnfree = lib.optionalAttrs (pkgs.config.allowUnfree or false) (
                  lib.genAttrs cfg.vm.prebuild (
                    t:
                    let
                      template = (import ../data/microvm-templates.nix).${t};
                    in
                    if template.probesUnfree or false then
                      inputs.self.lib.mkMicrovm {
                        system = pkgs.stdenv.hostPlatform.system;
                        template = template.module;
                        modules = [
                          ./microvm/work-slots.nix
                          { nixpkgs.config.allowUnfreePredicate = _: true; }
                        ];
                      }
                    else
                      inputs.self.packages.${pkgs.stdenv.hostPlatform.system}."microvm-${t}"
                  )
                );
              })

              # `nixarchy secret <subcommand>`. Its own file for the same reason
              # as the two above: tests/menu-verbs.nix reads the verbs out of
              # the command the Secrets rows exec. See pkgs/secret.nix for why
              # the host's age identity never leaves root, and why the
              # declaration line is printed rather than written.
              (pkgs.callPackage ../pkgs/secret.nix { })

              # `nixarchy-plugin <id>`, what the default plugins' rows and binds
              # call. Its own file so tests/options.nix runs the real command.
              (pkgs.callPackage ../pkgs/nixarchy-plugin.nix { omarchy = cfg.package; })

              # Why: docs/internals/modules/apps.md#one-name-for-the-commands-this-repo-adds-and-a-way
              (pkgs.writeShellApplication {
                name = "nixarchy";
                runtimeInputs = [
                  pkgs.coreutils
                  cfg.package # omarchy, for the fallthrough
                ];
                text = ''
                  # Routed by hand rather than by scanning a bin/ directory the way
                  # upstream's dispatcher does: these commands are separate
                  # derivations on PATH, not siblings in one tree, so there is no
                  # directory to scan. A handful of entries is not a table worth
                  # generating.
                  case "''${1:-}" in
                    search)   shift; exec nixarchy-search "$@" ;;
                    apply)    shift; exec nixarchy-apply "$@" ;;
                    verify)   shift; exec nixarchy-verify "$@" ;;
                    # Omarchy's `version` answers only "which Omarchy"; this prints
                    # both, which is the question someone on nixarchy is asking.
                    version)  shift; exec nixarchy-version "$@" ;;
                    explain)  shift; exec nixarchy-explain "$@" ;;
                    doctor)
                      if command -v nixarchy-doctor >/dev/null 2>&1; then
                        shift; exec nixarchy-doctor "$@"
                      fi
                      echo "The doctor is not installed -- it runs from the flake, so that it" >&2
                      echo "works on a machine that has not adopted nixarchy yet:" >&2
                      echo >&2
                      echo "  nix run github:olafkfreund/nixarchy#doctor" >&2
                      exit 1
                      ;;
                    pkg)
                      case "''${2:-}" in
                        add) shift 2; exec nixarchy-pkg-add "$@" ;;
                        remove) shift 2; exec nixarchy-pkg-remove "$@" ;;
                        new) shift 2; exec nixarchy-pkg-new "$@" ;;
                        undraft) shift 2; exec nixarchy-pkg-undraft "$@" ;;

                      esac
                      ;;
                    app)
                      case "''${2:-}" in
                        enable)  shift 2; exec nixarchy-app-enable "$@" ;;
                        disable) shift 2; exec nixarchy-app-disable "$@" ;;
                        remove)  shift 2; exec nixarchy-app-remove "$@" ;;
                      esac
                      ;;
                    # `nixarchy dev ...` is the terminal half of the Dev
                    # environments panel (#802): the plugin's own CLI, which
                    # comes with the panel and so is here wherever the devenv
                    # service is on. Every subcommand is forwarded, not just
                    # init, because the CLI grew list, templates, status and
                    # remove and a second list here would drift from it.
                    #
                    # Where devenv is off the CLI is absent, and this says what
                    # to turn on -- the same answer `nixarchy dev init` gave on
                    # such a machine before the plugin replaced it.
                    dev)
                      shift
                      if command -v nixarchy-devenv >/dev/null 2>&1; then
                        exec nixarchy-devenv "$@"
                      fi
                      echo "nixarchy: devenv is not enabled on this machine, so there is" >&2
                      echo "nothing for 'nixarchy dev' to drive." >&2
                      echo >&2
                      echo "  nixarchy-service-enable devenv && nixarchy apply" >&2
                      echo >&2
                      echo "or, in your own configuration:" >&2
                      echo >&2
                      echo "  programs.nixarchy.services.devenv.enable = true;" >&2
                      exit 1
                      ;;
                    # Without this row `nixarchy try foo` falls through to
                    # `exec omarchy try ...` and dies as "Unknown Omarchy command"
                    # -- omarchy's own dispatcher discovers only omarchy-*
                    # siblings, and nixarchy-try is not one.
                    #
                    # It is the Search picker's ctrl-t path too, so the whole
                    # feature is unreachable without it. Both halves shipped
                    # green: the picker's check greps that nixarchy-search SAYS
                    # `nixarchy try `, which is the call site, not the route.
                    # checks.options now asserts the route.
                    try) shift; exec nixarchy-try "$@" ;;
                    vm) shift; exec nixarchy-vm "$@" ;;
                    # Retired (#801): the Distrobox panel does all of it. Not
                    # listed in the usage above any more -- a help text naming a
                    # verb that prints "is retired" is the #538 defect wearing
                    # the opposite coat.
                    # A pointer for one release rather than falling through to
                    # `exec omarchy "$@"`, which would answer a command this
                    # project shipped with "Unknown Omarchy command: omarchy
                    # box" -- the #538 failure, in reverse.
                    box) echo "nixarchy box is retired -- boxes live in the Distrobox panel" \
                              "(Super+Alt+D, or the Boxes row in the menu)." >&2; exit 1 ;;
                    secret) shift; exec nixarchy-secret "$@" ;;

                    # The rest of them (#538). Every one of these was shipped,
                    # documented, and unreachable: without a row here the command
                    # reaches `exec omarchy "$@"`, and Omarchy's own dispatcher
                    # builds `omarchy-$(join_words ...)` and globs `omarchy-*`
                    # only -- so `nixarchy channel stable` died as "Unknown
                    # Omarchy command: omarchy channel stable".
                    #
                    # `try` was found by hand and fixed alone. Nothing generalised
                    # it, and the same bug was sitting in ten siblings. What makes
                    # that not happen again is not this list -- it is
                    # checks.options deriving the list from the commands' own
                    # `# omarchy:examples=nixarchy <verb>` headers and asserting
                    # every one of them routes. A command declares the verb it
                    # answers to; the check makes the dispatcher agree.
                    android) shift; exec nixarchy-android "$@" ;;
                    ask) shift; exec nixarchy-ask "$@" ;;
                    channel) shift; exec nixarchy-channel "$@" ;;
                    local-ai) shift; exec nixarchy-local-ai "$@" ;;
                    preview) shift; exec nixarchy-preview "$@" ;;
                    remote) echo "nixarchy remote is retired (#1462) -- use gliff: Setup > Remote desktop > Connect with gliff." >&2; exit 1 ;;
                    rollback) shift; exec nixarchy-rollback "$@" ;;
                    unfreeze) shift; exec nixarchy-unfreeze "$@" ;;

                    # Two-word verbs, in the shape `pkg`, `app` and `dev` already
                    # use. These are the ones a route check that matches
                    # `^ *<verb>)` cannot see, which is why the first version of
                    # that check passed over them.
                    #
                    # No bare fallthrough on the inner case: `nixarchy config`
                    # with no second word drops out of the inner `case` and
                    # reaches `exec omarchy "$@"`, which is the right answer --
                    # Omarchy has its own `config` and this port does not take the
                    # word from it.
                    config)
                      case "''${2:-}" in
                        repo) shift 2; exec nixarchy-config-repo "$@" ;;
                      esac
                      ;;
                    home)
                      case "''${2:-}" in
                        backup) shift 2; exec nixarchy-home-backup "$@" ;;
                      esac
                      ;;
                    reinstall)
                      case "''${2:-}" in
                        iso) shift 2; exec nixarchy-reinstall-iso "$@" ;;
                      esac
                      ;;
                    ""|--help|-h|help)
                      cat <<'USAGE'
                  nixarchy -- the Omarchy desktop, vendored for NixOS.

                  Commands this port adds:

                    nixarchy search [query]     Every package, NixOS option and app, in one picker
                    nixarchy pkg add <attr>     Add a nixpkgs package to the app selection
                    nixarchy pkg remove [attr]  Take one out again (no argument picks interactively)
                    nixarchy pkg new <url>      Draft a derivation for software in no repository
                    nixarchy pkg undraft [name] Take a draft's line out again (the draft file stays)
                    nixarchy app enable <id>    Select an app from the curated list
                    nixarchy app disable <id>   Deselect one
                    nixarchy app remove         Pick apps, packages and options to remove
                    nixarchy apply              Copy the selection into your flake and rebuild
                    nixarchy dev init <preset>  Scaffold a devenv project here (no argument lists them)
                    nixarchy dev list --json    Every devenv project under your roots
                                                The panel is Super+Alt+E, or Nixarchy > Dev environments
                    nixarchy try <app|attr>     Run something once without installing it
                    nixarchy vm <subcommand>    Disposable NixOS MicroVMs -- 'nixarchy vm help'
                    nixarchy doctor             What this machine needs to run nixarchy
                    nixarchy verify             Check the hardware nixarchy cannot test in a VM
                    nixarchy version            The Omarchy version and the nixarchy revision
                    nixarchy explain            What a Nix error means -- pipe a failure into it

                  This machine:

                    nixarchy channel [stable|unstable]  Which nixpkgs this machine follows
                    nixarchy preview            Boot this configuration in a VM before switching
                    nixarchy rollback           Go back to an earlier system generation
                    nixarchy unfreeze           Let this machine receive updates again
                    nixarchy config repo        Put /etc/nixos in git, with a remote and CI
                    nixarchy secret <subcommand> Passwords and keys, encrypted -- 'nixarchy secret help'
                    nixarchy home backup        Back up the desktop configuration in your home
                    nixarchy reinstall iso      Build an image that reinstalls this machine
                    nixarchy android            Connect an Android phone over Wi-Fi, for scrcpy
                    nixarchy ask                Ask the default agent, with the right skill chosen
                    nixarchy local-ai           Set up the local language model

                  Everything else is Omarchy's own, and reaches it unchanged:

                    nixarchy theme set <name>   = omarchy theme set <name>
                    nixarchy update             = omarchy update
                    omarchy commands            Every one of them

                  Both names work for those. They are the same scripts as on Arch,
                  which is why they keep Omarchy's name: a bug in one is a bug to
                  report upstream, not here.
                  USAGE
                      exit 0
                      ;;
                  esac

                  # Anything else is Omarchy's. Not a warning and not a wrapper:
                  # exec, so the exit status, the terminal and the signals are the
                  # command's own.
                  exec omarchy "$@"
                '';
              })

              # Copies the selection into the flake and switches. Kept separate
              # from enabling so several apps can be picked before anything builds.
              (pkgs.writeShellApplication {
                name = "nixarchy-apply";
                runtimeInputs = [
                  (pkgs.callPackage ../pkgs/branch-guard.nix { })
                  pkgs.coreutils
                  pkgs.diffutils
                  pkgs.getent
                  pkgs.gnugrep
                  pkgs.git
                  pkgs.gnused
                  pkgs.util-linux # flock holds the copy, stage and switch together
                  # nh rather than nixos-rebuild: a progress view that says what is
                  # building and how far along it is, and a package diff against the
                  # running generation once it lands. Both matter more here than
                  # anywhere else -- this is the command a menu pick runs, in front
                  # of someone who just clicked "install" and has no other signal
                  # that anything is happening. It is also the smaller closure of
                  # the two, by about 200 MiB.
                  pkgs.nh
                  # systemd-run and systemctl, for --detach (#765).
                  pkgs.systemd
                  # --status --json, which is the CONTRACT half of that output
                  # and so must be valid JSON rather than a printf that happens
                  # to look like it (#986). Declared because this is a
                  # writeShellApplication inherits the caller's PATH after its
                  # runtimeInputs: an undeclared jq could work on one machine
                  # and produce a wrong answer on another.
                  pkgs.jq
                ];
                text = ''
                  # The two answers as flags, for a caller with no terminal (#765).
                  # Anything else exits 2: an unknown flag must never mean "switch".
                  yes="" nopreview="" detach="" status="" json="" wantlog="" follow="" invocation="" release_home="" homeplan=""
                  within="" keep="" undo=""
                  expect=()
                  usage() {
                    echo "usage: nixarchy-apply [--yes] [--no-preview] [--detach]" >&2
                    echo "                      [--expect-sha256 <part>=<sha256>]..." >&2
                    echo "                      [--confirm-within <n>s|<n>m|<n>h]" >&2
                    echo "       nixarchy-apply --confirm | --undo" >&2
                    echo "       nixarchy-apply --release-home [--yes] [--no-preview]" >&2
                    echo "       nixarchy-apply --status [--json]" >&2
                    echo "       nixarchy-apply --home-plan [--json]" >&2
                    echo "       nixarchy-apply --log [--follow] [--invocation <id>]" >&2
                    echo "" >&2
                    echo "  --json is a stable contract; the plain --status output is NOT." >&2
                    exit 2
                  }
                  for arg in "$@"; do
                    if [ "$arg" = --home-plan ]; then homeplan=1; fi
                  done
                  if [ -n "$homeplan" ]; then
                    for arg in "$@"; do
                      case "$arg" in
                        --home-plan | --json) ;;
                        *) usage ;;
                      esac
                    done
                  fi
                  while [ $# -gt 0 ]; do
                    case "$1" in
                      --yes) yes=1 ;;
                      --no-preview) nopreview=1 ;;
                      --detach) detach=1 ;;
                      --release-home) release_home=1 ;;
                      --status) status=1 ;;
                      --home-plan) homeplan=1 ;;
                      --json) json=1 ;;
                      --confirm) keep=1 ;;
                      --undo) undo=1 ;;
                      --confirm-within) shift; within=''${1:?--confirm-within needs a time, such as 5m} ;;
                      --confirm-within=*) within=''${1#--confirm-within=}; [ -n "$within" ] || usage ;;
                      --log) wantlog=1 ;;
                      --follow) follow=1 ;;
                      --invocation) shift; invocation=''${1:?--invocation needs an id}; asked=1 ;;
                      # Repeatable, <part>=<sha256>. Opt-in on purpose (#979,
                      # #967): a caller that checked a file says so, and one that
                      # did not is neither protected nor blocked. The other shape
                      # -- refuse every changed file from every caller -- shipped
                      # and was reverted the same evening, because the callers
                      # that cannot answer are exactly the ones it stopped.
                      --expect-sha256) shift; expect+=("''${1:?--expect-sha256 needs <part>=<sha256>}") ;;
                      # The --detach branch forwards these into the unit, and a
                      # unit's command line is easier to read with one word per
                      # pair. #986: before this they were dropped entirely, so a
                      # caller that pinned what it checked and asked for a
                      # detached build got an UNPINNED build and no warning --
                      # exactly the guarantee the flag exists to give, missing in
                      # the mode a panel actually uses.
                      --expect-sha256=*) expect+=("''${1#--expect-sha256=}") ;;
                      *) usage ;;
                    esac
                    shift
                  done

                  if [ -n "$release_home" ] && { [ -n "$detach" ] || [ -n "$status" ] || [ -n "$wantlog" ]; }; then
                    echo "nixarchy-apply: --release-home cannot be combined with --detach, --status or --log" >&2
                    exit 2
                  fi

                  # A change that goes back by itself (#2513). The service does the work;
                  # this asks it, with the right to switch that nh would use.
                  as_root() {
                    local how="''${NH_ELEVATION_STRATEGY:-/run/wrappers/bin/pkexec}"
                    if [ "$(id -u)" = 0 ] || [ "$how" = none ]; then
                      "$@"
                      return
                    fi
                    case "$how" in
                      /*) ;;
                      auto) how=/run/wrappers/bin/sudo ;;
                      *) how=/run/wrappers/bin/$how ;;
                    esac
                    # `env`: the program the polkit rule of #765 knows.
                    "$how" env "$@"
                  }
                  if [ -n "$keep$undo" ]; then
                    if [ -n "$keep" ] && [ -n "$undo" ] || [ -n "$yes$nopreview$detach$status$json$wantlog$follow$invocation$release_home$homeplan$within" ] || [ "''${#expect[@]}" -gt 0 ]; then
                      usage
                    fi
                    if [ -n "$undo" ]; then
                      answer=$(as_root ${confirm} undo) || exit
                      if [ "$(jq -r .state <<<"$answer")" != undone ]; then
                        echo "nixarchy-apply: not undone: $answer" >&2
                        exit 1
                      fi
                      echo "Went back: the system from before the change runs again."
                      exit 0
                    fi
                    answer=$(as_root ${confirm} confirm "''${SSH_CONNECTION:-}") || exit
                    if [ "$(jq -r .state <<<"$answer")" != confirmed ]; then
                      echo "nixarchy-apply: not confirmed: $answer" >&2
                      exit 1
                    fi
                    echo "Confirmed: this system stays, and boots from now on."
                    PATH=/run/current-system/sw/bin:$PATH nixarchy-default-install --settle ||
                      echo "A default you chose is still pending; the next 'nixarchy apply' tries again."
                    exit 0
                  fi
                  seconds=""
                  if [ -n "$within" ]; then
                    if [ -n "$status$wantlog$release_home$homeplan" ]; then usage; fi
                    [[ $within =~ ^([1-9][0-9]{0,4})([smh])$ ]] || usage
                    seconds=''${BASH_REMATCH[1]}
                    case "''${BASH_REMATCH[2]}" in
                      m) seconds=$((seconds * 60)) ;;
                      h) seconds=$((seconds * 3600)) ;;
                    esac
                    if [ "$seconds" -lt 30 ] || [ "$seconds" -gt 86400 ]; then
                      echo "nixarchy-apply: --confirm-within takes from 30s to 24h" >&2
                      exit 2
                    fi
                    # Set by --detach: inside its unit this login's variable is gone.
                    connection=''${NIXARCHY_SSH_CONNECTION-''${SSH_CONNECTION:-}}
                  fi
                  file="''${XDG_CONFIG_HOME:-$HOME/.config}/nixarchy/apps.nix"
                  flake="''${NIXARCHY_FLAKE:-${cfg.flake}}"

                  # Why: docs/internals/modules/lessons.md#the-rebuild-asks-through-polkit
                  # A supervised user unit, so a closed window or a shell restart
                  # cannot kill a switch halfway; its state and log are the unit's.
                  # The detached rebuild's state, for callers (#979).
                  #
                  # SubState and InvocationID decide "none", NEVER Result: the
                  # unit runs with RemainAfterExit and without --collect (see the
                  # detach block below for why), and a unit that has never run
                  # reads Result=success ExecMainStatus=0. Reading Result first
                  # answers "succeeded" for a rebuild that never happened, which
                  # is the one wrong answer that matters.
                  # Separator \037, not tab: `read` collapses empty tab-separated fields, and
                  # any field here may be empty (AGENTS.md 13).
                  rebuild_state() {
                    local sub res code inv key value props
                    props=$(systemctl --user show -p SubState -p Result -p ExecMainStatus -p InvocationID nixarchy-rebuild 2>/dev/null) || true
                    while IFS='=' read -r key value; do
                      case "$key" in
                        SubState) sub=$value ;;
                        Result) res=$value ;;
                        ExecMainStatus) code=$value ;;
                        InvocationID) inv=$value ;;
                      esac
                    done <<< "$props"
                    sub=''${sub:-} res=''${res:-} code=''${code:-} inv=''${inv:-}
                    # `dead` is NONE whether or not an InvocationID survives it
                    # (#986 item 3). A unit left over from an earlier session --
                    # stopped, or reset-failed -- keeps its InvocationID while
                    # holding no result for THIS session, and requiring an empty
                    # id here reported that stale run as the current one. That is
                    # the same class as reading Result first, which the comment
                    # above already warns about: an answer about a run that is
                    # not the one being asked about.
                    if [ -z "$sub" ] || [ "$sub" = dead ]; then
                      printf 'none\037\037\037\n'
                      return
                    fi
                    case "$sub" in
                      running | start*) printf 'running\037%s\037%s\037%s\n' "$res" "$code" "$inv" ;;
                      *)
                        if [ "$res" = success ] && [ "''${code:-0}" = 0 ]; then
                          printf 'succeeded\037%s\037%s\037%s\n' "$res" "$code" "$inv"
                        else
                          printf 'failed\037%s\037%s\037%s\n' "$res" "$code" "$inv"
                        fi
                        ;;
                    esac
                  }

                  # Queries act and exit: they are not an apply.
                  if [ -n "$status" ]; then
                    IFS=$'\037' read -r st res code inv < <(rebuild_state)
                    if [ "$st" != failed ]; then
                      code=0
                    else
                      case "$code" in
                        "" | *[!0-9]*) code=1 ;;
                        *) while [[ $code == 0* && $code != 0 ]]; do code=''${code#0}; done ;;
                      esac
                    fi
                    if [ -n "$json" ]; then
                      # jq, not printf: --json is the CONTRACT half of this
                      # output (nixarchy-flatsnap parses it), and a contract that
                      # emits invalid JSON the first time systemd says something
                      # with a quote in it is not one. `exit` stays a number and
                      # `invocation` stays null-or-string.
                      jq -cn --arg state "$st" --arg result "$res" \
                        --argjson exit "$code" \
                        --arg inv "$inv" --argjson confirm "$(${confirm} status)" \
                        '{state: $state, result: $result, exit: $exit,
                          invocation: (if $inv == "" then null else $inv end), confirm: $confirm}'
                    else
                      echo "$st''${inv:+ (invocation $inv)}"
                    fi
                    exit 0
                  fi

                  if [ -n "$wantlog" ]; then
                    if [ -z "$invocation" ]; then
                      IFS=$'\037' read -r _ _ _ invocation < <(rebuild_state)
                    fi
                    # That run, not everything the unit ever did.
                    # --no-pager and -o cat: a caller reading this is a script
                    # or a panel, and a pager on a pipe is a hang rather than
                    # output (#986 item 3). With no invocation to scope it -- a
                    # machine that has never detached -- the unit's whole history
                    # would be dumped, so it is capped.
                    jscope=()
                    # The current run by its start time and identity, not by
                    # invocation (#1209): a line its process writes just before
                    # exiting can reach the journal without the invocation, but
                    # never without the SyslogIdentifier --detach gives the unit.
                    # Microseconds, not --timestamp=unix: that rounds down to the
                    # second, and the previous run's last lines (or the stop that
                    # precedes a new --detach) would fall inside the window.
                    start=
                    if [ -z "''${asked:-}" ] && [ -n "$invocation" ]; then
                      start=$(systemctl --user show -p InactiveExitTimestamp --timestamp=us+utc --value nixarchy-rebuild 2>/dev/null || true)
                    fi
                    if [ -n "$start" ]; then
                      set --
                      if [ -n "$follow" ]; then set -- -f; fi
                      exec journalctl --user --no-pager -o cat --since "$start" "$@" \
                        _SYSTEMD_USER_UNIT=nixarchy-rebuild.service + \
                        USER_UNIT=nixarchy-rebuild.service + \
                        SYSLOG_IDENTIFIER=nixarchy-rebuild
                    fi
                    if [ -n "$invocation" ]; then
                      jscope=(--invocation="$invocation")
                    else
                      # No invocation to scope it: a machine that has never
                      # detached would otherwise get the unit's whole history.
                      jscope=(-n 200)
                    fi
                    [ -n "$follow" ] && jscope+=(-f)
                    exec journalctl --user -u nixarchy-rebuild --no-pager -o cat "''${jscope[@]}"
                  fi

                  # Refuse a checkout on a branch nobody chose to deploy (#1037):
                  # after the read-only modes above, before anything is written.
                  # Not in the --detach parent -- the panel ignores its output,
                  # so the unit refuses instead, where the panel can see it.
                  [ -n "$detach" ] || [ -n "$homeplan" ] || nixarchy-branch-guard "$flake"

                  if [ -z "$homeplan" ] && ${confirm} busy; then
                    echo "nixarchy-apply: a system change waits for its confirmation; nothing was copied or built." >&2
                    echo "  Keep it: nixarchy-apply --confirm    Go back: nixarchy-apply --undo" >&2
                    exit 5
                  fi
                  if [ -n "$detach" ]; then
                    [ -n "$yes" ] || {
                      echo "nixarchy-apply: --detach needs --yes: a unit has no terminal to answer" >&2
                      exit 2
                    }
                    # SubState, not ActiveState: RemainAfterExit keeps a finished
                    # rebuild "active" (SubState exited) so its result stays readable.
                    case "$(systemctl --user show -p SubState --value nixarchy-rebuild 2>/dev/null || true)" in
                      running | start*)
                        echo "nixarchy-apply: a rebuild is already running." >&2
                        echo "  Follow it with: journalctl --user -fu nixarchy-rebuild" >&2
                        exit 3
                        ;;
                      "" | dead) ;;
                      *)
                        systemctl --user stop nixarchy-rebuild 2>/dev/null || true
                        systemctl --user reset-failed nixarchy-rebuild 2>/dev/null || true
                        ;;
                    esac
                    # No NoNewPrivileges: elevation goes through the setuid pkexec.
                    # Rate limit off: a build log is bursty, and it is the log a
                    # failure needs. No --collect: it unloads a FAILED unit at once,
                    # which then reads Result=success -- the one result that matters.
                    # SyslogIdentifier: --log finds this run's lines by it (#1209).
                    systemd-run --user --unit=nixarchy-rebuild \
                      -p RemainAfterExit=yes -p LogRateLimitIntervalSec=0 \
                      -p SyslogIdentifier=nixarchy-rebuild \
                      --setenv=NIXARCHY_FLAKE="$flake" \
                      --setenv=NIXARCHY_SSH_CONNECTION="''${connection:-}" \
                      --setenv=ALLOW_BRANCH_DEPLOY="''${ALLOW_BRANCH_DEPLOY:-}" \
                      --setenv=XDG_CONFIG_HOME="''${XDG_CONFIG_HOME:-$HOME/.config}" \
                      --setenv=XDG_STATE_HOME="''${XDG_STATE_HOME:-$HOME/.local/state}" \
                      --setenv=NH_ELEVATION_STRATEGY="''${NH_ELEVATION_STRATEGY:-/run/wrappers/bin/pkexec}" \
                      -- "$(readlink -f "$0")" --yes --no-preview \
                        ''${within:+"--confirm-within=$within"} \
                      ''${expect+"''${expect[@]/#/--expect-sha256=}"}
                    echo "Rebuilding in the background. Follow it with:"
                    echo "  journalctl --user -fu nixarchy-rebuild"
                    exit 0
                  fi

                  # Why: docs/internals/modules/apps.md#where-the-selection-lands
                  base="$flake"
                  # uname -n, not hostname(1): the latter would depend on the
                  # caller's PATH. uname is already supplied by coreutils and
                  # reports the same name.
                  host=$(uname -n)
                  if [ -d "$flake/hosts/$host" ]; then
                    base="$flake/hosts/$host"
                  fi
                  dest="$base/nixarchy-apps.nix"

                  # Why: docs/internals/modules/apps.md#a-flake-cannot-read-a-file-outside-its-own-tree-so
                  srcdir="''${XDG_CONFIG_HOME:-$HOME/.config}/nixarchy"

                  select_home_src() {
                    if [ -f "$pinned/home.nix" ]; then
                      printf '%s\n' "$pinned/home.nix" || return 1
                    else
                      local src="$srcdir/home.nix"
                      if [ -f "$src" ]; then printf '%s\n' "$src" || return 1; fi
                    fi
                    return 0
                  }

                  snapshot_home() {
                    home_snap=""
                    home_state=absent
                    home_srcmsg="$srcdir/home.nix"
                    local src
                    src=$(select_home_src) || return 1
                    if [ -n "$src" ]; then
                      home_snap="$pinned/home.snap"
                      cp "$src" "$home_snap" || return 1
                    fi
                  }

                  classify_home() {
                    home_state=absent
                    if [ -n "$home_snap" ]; then
                      if [ ! -f "$home_snap" ]; then
                        echo "nixarchy-apply: cannot compare home.nix with the seed" >&2
                        return 1
                      fi
                      local rc
                      if cmp -s "$home_snap" "$1"; then
                        home_state=seed
                      else
                        rc=$?
                        if [ "$rc" -eq 1 ]; then
                          home_state=edited
                        else
                          echo "nixarchy-apply: cannot compare home.nix with the seed" >&2
                          return 1
                        fi
                      fi
                    fi
                  }

                  valid_user() {
                    local LC_ALL=C
                    [[ $1 =~ ^[a-zA-Z0-9_.][a-zA-Z0-9_.-]*$ ]]
                  }

                  read_owner() {
                    owner=""
                    [ -f "$dest" ] || return 0
                    local candidates exact rc
                    rc=0
                    candidates=$(grep -cE '^[[:space:]]*home-manager\.users\.' "$dest" 2>/dev/null) || rc=$?
                    [ "$rc" -le 1 ] || { echo "nixarchy-apply: cannot read $dest" >&2; return 1; }
                    rc=0
                    exact=$(grep -cE '^[[:space:]]*home-manager\.users\."[^"]+"\.imports[[:space:]]*=' "$dest" 2>/dev/null) || rc=$?
                    [ "$rc" -le 1 ] || { echo "nixarchy-apply: cannot read $dest" >&2; return 1; }
                    if [ "$candidates" -eq 0 ]; then
                      return 0
                    fi
                    if [ "$candidates" -eq 1 ] && [ "$exact" -eq 1 ]; then
                      owner=$(sed -nE 's/^[[:space:]]*home-manager\.users\."([^"]+)"\.imports[[:space:]]*=.*/\1/p' "$dest") || return 1
                      if valid_user "$owner"; then
                        return 0
                      fi
                    fi
                    owner=""
                    echo "nixarchy-apply: $dest names several home owners (or an unparseable one); fix it by hand" >&2 || return 1
                    return 1
                  }

                  home_decide() {
                    if [ -z "$1" ]; then
                      if [ "$3" = edited ]; then printf '%s\n' claim || return 1; else printf '%s\n' keep || return 1; fi
                    elif [ "$1" = "$2" ]; then
                      if [ "$3" = absent ]; then printf '%s\n' keep || return 1; else printf '%s\n' copy || return 1; fi
                    elif [ "$3" = edited ]; then
                      printf '%s\n' refuse || return 1
                    else
                      printf '%s\n' keep || return 1
                    fi
                  }

                  home_refusal_text() {
                    printf '%s' "nixarchy-apply: home.nix belongs to $1; $2 has edited theirs. Ask $1 to apply, or run nixarchy-apply --release-home to give the host up."
                  }

                  home_decision() {
                    local user=$1
                    if ! valid_user "$user"; then
                      echo "nixarchy-apply: invalid user name: $user" >&2
                      return 1
                    fi
                    home_action=$(home_decide "$owner" "$user" "$home_state") || return 1
                    render_user=""
                    home_message=""
                    case "$home_action" in
                      claim | copy) render_user="$user" ;;
                      keep) render_user="$owner" ;;
                      refuse) home_message=$(home_refusal_text "$owner" "$user") || return 1 ;;
                    esac
                  }

                  no_flake_msg="nixarchy: flake directory '$flake' does not exist."$'\n'"Set programs.nixarchy.flake, or export NIXARCHY_FLAKE."

                  if [ -n "$homeplan" ]; then
                    plan_fail() {
                      local error=$1
                      error=''${error:-nixarchy-apply: cannot inspect home.nix}
                      if [ -n "$json" ]; then
                        jq -cn --arg e "$error" '{version:1,error:$e}'
                      fi
                      printf '%s\n' "$error" >&2
                      exit 1
                    }
                    [ -d "$flake" ] || plan_fail "$no_flake_msg"
                    pinned=$(mktemp -d 2>&1) || plan_fail "$pinned"
                    trap 'rm -rf "$pinned"' EXIT
                    user=$(id -un 2>&1) || plan_fail "$user"
                    { snapshot_home && classify_home ${homeTemplate} && read_owner && home_decision "$user"; } 2>"$pinned/err" || plan_fail "$(cat "$pinned/err")"
                    if [ -n "$json" ]; then
                      jq -cn --arg owner "$owner" --arg caller "$user" \
                        --arg state "$home_state" --arg action "$home_action" \
                        --arg renderUser "$render_user" --arg message "$home_message" \
                        '{version:1,owner:(if $owner == "" then null else $owner end),
                          caller:$caller,state:$state,action:$action,
                          renderUser:(if $renderUser == "" then null else $renderUser end),
                          message:(if $message == "" then null else $message end)}'
                    else
                      printf 'home owner: %s; caller: %s; home.nix: %s; apply would: %s\n' \
                        "''${owner:-none}" "$user" "$home_state" "$home_action"
                    fi
                    exit 0
                  fi

                  [ -f "$file" ] || { echo "no $file" >&2; exit 1; }
                  [ -d "$flake" ] || {
                    echo "$no_flake_msg" >&2
                    exit 1
                  }

                  last=$(${confirm} status)
                  if [ "$(jq -r .state <<<"$last")" = undone ]; then
                    echo "NOTE: the last change was undone ($(jq -r .reason <<<"$last")). What you picked is still in the selection,"
                    echo "  so this applies it again. Take it out first if it was the cause: nixarchy app remove"
                    echo
                  fi
                  echo "Enabled apps:"
                  grep -E "^[[:space:]]*[a-z0-9_-]+\.enable" "$file" || echo "  (none)"
                  echo

                  mkdir -p "$base/nixarchy"

                  imports=""
                  copied=""
                  # What apply last wrote to each copy, so an edit made in the flake
                  # itself is told apart from a new pick -- and kept, not overwritten.
                  applied="''${XDG_STATE_HOME:-$HOME/.local/state}/nixarchy/applied"
                  mkdir -p "$applied"
                  exec 9>"$applied/lock"
                  # Held through this run's prompts, so a --yes run (the panel's
                  # detached unit) must not wait on it: the other run may be
                  # sitting at "Build and switch now?" with nobody there (#1276).
                  if ! flock -n 9; then
                    if [ -n "$yes" ]; then
                      echo "nixarchy-apply: a write or another apply is running (it may be waiting at a prompt); try again when it finishes" >&2
                      exit 1
                    fi
                    echo "nixarchy-apply: waiting for a write or another apply to finish..." >&2
                    flock 9
                  fi

                  replace_file() {
                    local src=$1 dst=$2 tmp
                    # In the flake root, outside the `nixarchy` path staged below,
                    # so a run killed mid-copy leaves nothing for git add to take.
                    tmp=$(mktemp "$base/.nixarchy-copy.XXXXXX") || return 1
                    cp "$src" "$tmp" || { rm -f "$tmp" || :; return 1; }
                    if [ -f "$dst" ]; then
                      chmod --reference="$dst" "$tmp" || { rm -f "$tmp" || :; return 1; }
                    else
                      chmod --reference="$src" "$tmp" || { rm -f "$tmp" || :; return 1; }
                    fi
                    # nh evaluates a root-owned flake as the user: a 0600 copy stops it (#2367).
                    chmod a+r "$tmp" || { rm -f "$tmp" || :; return 1; }
                    mv "$tmp" "$dst" || { rm -f "$tmp" || :; return 1; }
                  }
                  # An unchanged copy skips replace_file; it still must be readable
                  # (#2367). Nothing to do when it is; a copy we may not chmod
                  # (another owner, in a shared flake) is replaced by one we own.
                  make_readable() {
                    local src=$1 dst=$2 mode
                    mode=$(stat -c %A "$dst") || return 1
                    case $mode in ?r??r??r??) return 0 ;; esac
                    chmod a+r "$dst" 2>/dev/null || replace_file "$src" "$dst" || return 1
                  }
                  # flatsnap: written by the nixarchy-flatsnap plugin (#904). Like the
                  # others it is copied only when it exists, so a machine without
                  # the plugin imports exactly what it did before.
                  # #979: build only what the caller checked. Opt-in -- an empty
                  # array means nothing is asserted and nothing is refused, which
                  # is why this can exist at all where #967's blanket refusal
                  # could not. Checked BEFORE the copy loop, so a mismatch copies
                  # nothing and builds nothing.
                  # A SNAPSHOT is taken and the snapshot is hashed, so what gets
                  # built is the exact bytes that were checked (#986 item 2).
                  # Hashing the file and copying it later reads it twice, 28 lines
                  # apart with nothing held in between -- a write in that window
                  # was built unchecked, which is the guarantee this flag exists
                  # to give. No shared lock is needed for this: the caller's file
                  # can change freely afterwards, and what is built is still what
                  # it pinned. The apply lock above serialises concurrent applies,
                  # not edits to the caller's file.
                  pinned=$(mktemp -d)
                  trap 'rm -rf "$pinned"' EXIT
                  for pair in ''${expect+"''${expect[@]}"}; do
                    part=''${pair%%=*}
                    want=''${pair#*=}
                    file="$srcdir/$part.nix"
                    if [ -f "$file" ]; then
                      cp "$file" "$pinned/$part.nix"
                      have=$(sha256sum <"$pinned/$part.nix" | cut -d" " -f1)
                    else
                      have=""
                    fi
                    if [ "$have" != "$want" ]; then
                      echo "nixarchy-apply: $part.nix is not what you checked." >&2
                      echo "  you passed: $want" >&2
                      echo "  on disk:    ''${have:-<no such file>}" >&2
                      echo "  Nothing was copied and nothing was built." >&2
                      exit 4
                    fi
                  done

                  # A draft is the user's package code. Refuse a changed flake
                  # copy before writing any selection file or starting a switch.
                  if [ -d "$srcdir/packages" ]; then
                    for src in "$srcdir"/packages/*.nix; do
                      [ -f "$src" ] || continue
                      dst="$base/nixarchy/packages/$(basename "$src")"
                      record="$applied/$(printf '%s' "$dst" | sha256sum | cut -c1-16)"
                      # No record means no apply has written it yet (as on the first
                      # apply after this check arrived): not evidence of an edit,
                      # the same rule the selection files follow below.
                      if [ -f "$dst" ] && [ -f "$record" ] && ! diff -q "$src" "$dst" >/dev/null &&
                         ! sha256sum <"$dst" | cmp -s - "$record"; then
                        echo "nixarchy: $dst was edited in the flake; move your changes into $src before applying." >&2
                        exit 1
                      fi
                    done
                  fi

                  account_exists() {
                    getent passwd "$1" >/dev/null 2>&1 || return $?
                  }

                  release_allowed() {
                    [ "$1" = "$2" ] && return 0
                    # getent reads an all-digit key as a UID, so it cannot answer for such a login: fail closed.
                    case "$1" in
                      *[!0-9]*) ;;
                      *) echo "nixarchy-apply: cannot tell whether $1 still has an account (getent reads an all-digit name as a UID); not releasing" >&2 || return 1
                         return 1 ;;
                    esac
                    local rc=0
                    account_exists "$1" || rc=$?
                    case "$rc" in
                      0) echo "nixarchy-apply: home.nix belongs to $1, who still has an account; only $1 can release it" >&2 || return 1 ;;
                      2) return 0 ;;
                      *) echo "nixarchy-apply: cannot tell whether $1 still has an account (getent exited $rc); not releasing" >&2 || return 1 ;;
                    esac
                    return 1
                  }

                  remove_file() {
                    rm -f -- "$1" || return 1
                  }

                  restore_one() {
                    if [ -f "$1" ]; then
                      cp -p "$1" "$2" || return 1
                    else
                      rm -f -- "$2" || return 1
                    fi
                  }

                  write_home_pair() {
                    local copy="$base/nixarchy/home.nix" record kept tmp changed=0
                    record="$applied/$(printf '%s' "$copy" | sha256sum | cut -c1-16)" || return 1
                    rm -f "$pinned/home.bak" "$pinned/dest.bak" || return 1
                    if [ -f "$copy" ]; then cp -p "$copy" "$pinned/home.bak" || return 1; fi
                    if [ -f "$dest" ]; then cp -p "$dest" "$pinned/dest.bak" || return 1; fi
                    # A copy already equal to the snapshot loses nothing; one with no
                    # record (orphan or hand-made) is as unrecorded as an edited one.
                    if [ -f "$copy" ] && { [ "$1" != write ] || ! cmp -s "$copy" "$home_snap"; } && { [ ! -f "$record" ] || ! sha256sum <"$copy" | cmp -s - "$record"; }; then
                      kept="$applied/home.nix.edited-in-flake.$(date +%Y%m%d%H%M%S)" || return 1
                      cp "$copy" "$kept" || return 1
                      echo "NOTE: $copy was edited in the flake since the last apply." || return 1
                      echo "  Your version is kept at $kept -- move the change into" || return 1
                      echo "  $home_srcmsg, which is the file apply copies from." || return 1
                    fi
                    if [ "$1" = write ]; then
                      if [ ! -f "$copy" ] || ! cmp -s "$copy" "$home_snap"; then
                        replace_file "$home_snap" "$copy" || {
                          restore_one "$pinned/home.bak" "$copy" || :
                          restore_one "$pinned/dest.bak" "$dest" || :
                          return 1
                        }
                        changed=1
                      else
                        make_readable "$home_snap" "$copy" || return 1
                      fi
                      replace_file "$2" "$dest" || {
                        restore_one "$pinned/home.bak" "$copy" || :
                        restore_one "$pinned/dest.bak" "$dest" || :
                        return 1
                      }
                      tmp=$(mktemp "$applied/.home-record.XXXXXX") || {
                        restore_one "$pinned/home.bak" "$copy" || :
                        restore_one "$pinned/dest.bak" "$dest" || :
                        return 1
                      }
                      sha256sum <"$copy" >"$tmp" || {
                        rm -f "$tmp" || :
                        restore_one "$pinned/home.bak" "$copy" || :
                        restore_one "$pinned/dest.bak" "$dest" || :
                        return 1
                      }
                      mv "$tmp" "$record" || {
                        rm -f "$tmp" || :
                        restore_one "$pinned/home.bak" "$copy" || :
                        restore_one "$pinned/dest.bak" "$dest" || :
                        return 1
                      }
                      if [ "$changed" -eq 1 ]; then copied="$copied home"; fi
                    elif [ "$1" = release ]; then
                      replace_file "$2" "$dest" || {
                        restore_one "$pinned/home.bak" "$copy" || :
                        restore_one "$pinned/dest.bak" "$dest" || :
                        return 1
                      }
                      remove_file "$copy" || {
                        restore_one "$pinned/home.bak" "$copy" || :
                        restore_one "$pinned/dest.bak" "$dest" || :
                        return 1
                      }
                      rm -f "$record" || {
                        restore_one "$pinned/home.bak" "$copy" || :
                        restore_one "$pinned/dest.bak" "$dest" || :
                        return 1
                      }
                    else
                      return 1
                    fi
                  }

                  snapshot_home ${homeTemplate} || exit 1
                  classify_home ${homeTemplate} || exit 1
                  user=$(id -un)
                  read_owner || exit 1
                  render_user=""
                  if [ -n "$release_home" ]; then
                    if [ -z "$owner" ]; then
                      echo "no home owner; nothing to release"
                      exit 0
                    fi
                    release_allowed "$owner" "$user" || exit 1
                    released=$owner
                    owner=""
                    home_action=release
                  else
                    home_decision "$user" || exit 1
                    if [ "$home_action" = refuse ]; then
                      echo "$home_message" >&2
                      exit 1
                    fi
                  fi
                  if [ -n "$render_user" ] && ! valid_user "$render_user"; then
                    echo "nixarchy-apply: invalid user name: $render_user" >&2
                    exit 1
                  fi

                  for part in apps services advanced flatsnap; do
                    # The snapshot, for a part the caller pinned: the bytes that
                    # were hashed above, not whatever is on disk now (#986).
                    # `srcmsg` is what a MESSAGE names, always the user's own
                    # file -- telling somebody to edit a temp directory would be
                    # worse than the race this fixes.
                    srcmsg="$srcdir/$part.nix"
                    if [ -f "$pinned/$part.nix" ]; then
                      src="$pinned/$part.nix"
                    else
                      src="$srcmsg"
                    fi
                    [ -f "$src" ] || continue

                    dst="$base/nixarchy/$part.nix"
                    imports="$imports ./nixarchy/$part.nix"
                    record="$applied/$(printf '%s' "$dst" | sha256sum | cut -c1-16)"
                    if [ -f "$dst" ] && diff -q "$src" "$dst" >/dev/null; then
                      make_readable "$src" "$dst"
                      sha256sum <"$dst" >"$record"
                      continue
                    fi
                    if [ -f "$dst" ] && [ -f "$record" ] && ! sha256sum <"$dst" | cmp -s - "$record"; then
                      kept="$applied/$part.nix.edited-in-flake.$(date +%Y%m%d%H%M%S)"
                      cp "$dst" "$kept"
                      echo "NOTE: $dst was edited in the flake since the last apply."
                      echo "  Your version is kept at $kept -- move the change into"
                      echo "  $srcmsg, which is the file apply copies from."
                    fi
                    replace_file "$src" "$dst"
                    sha256sum <"$dst" >"$record"
                    copied="$copied $part"
                  done

                  # Draft derivations from `nixarchy pkg new` ride along:
                  # apps.nix names them as ./packages/<name>.nix, a path
                  # relative to the COPY, so they must sit beside it or the
                  # uncommented line fails evaluation with "path does not
                  # exist". Copies accumulate and are never deleted here --
                  # removing a draft from the flake is an edit to a tree the
                  # user owns, not this tool's call.
                  if [ -d "$srcdir/packages" ]; then
                    mkdir -p "$base/nixarchy/packages"
                    for src in "$srcdir"/packages/*.nix; do
                      [ -f "$src" ] || continue
                      dst="$base/nixarchy/packages/$(basename "$src")"
                      if [ -f "$dst" ] && diff -q "$src" "$dst" >/dev/null; then
                        make_readable "$src" "$dst"
                        record="$applied/$(printf '%s' "$dst" | sha256sum | cut -c1-16)"
                        sha256sum <"$dst" >"$record"
                        continue
                      fi
                      replace_file "$src" "$dst"
                      record="$applied/$(printf '%s' "$dst" | sha256sum | cut -c1-16)"
                      sha256sum <"$dst" >"$record"
                      copied="$copied packages/$(basename "$src")"
                    done
                  fi

                  # Only what exists is imported. A machine seeded before
                  # services.nix existed has two files, not three, and a stub
                  # importing a path that is not there fails to evaluate.
                  tmp=$(mktemp "$dest.XXXXXX")
                  {
                    if [ -n "$render_user" ]; then
                      sed -e "s|@USER@|$render_user|g" -e "s|@IMPORTS@|$imports|g" ${homeAppsTemplate}
                    else
                      echo "# Generated by nixarchy-apply. Do not edit -- your files"
                      echo "# are ~/.config/nixarchy/{apps,services,advanced,flatsnap}.nix and"
                      echo "# this is regenerated from them on every apply."
                      echo "{"
                      echo "  imports = [$imports ];"
                      echo "}"
                    fi
                  } >"$tmp"
                  # mktemp makes 0600; a first-ever file must stay readable to the next user.
                  [ -f "$dest" ] || chmod 0644 "$tmp" || exit 1
                  case "$home_action" in
                    claim | copy)
                      write_home_pair write "$tmp" || { rm -f "$tmp"; exit 1; }
                      rm -f "$tmp"
                      ;;
                    release)
                      write_home_pair release "$tmp" || { rm -f "$tmp"; exit 1; }
                      rm -f "$tmp"
                      echo "released home.nix from $released"
                      ;;
                    *)
                      if [ -f "$dest" ]; then
                        chmod --reference="$dest" "$tmp"
                      else
                        chmod 0644 "$tmp"
                      fi
                      chmod a+r "$tmp" # #2367, as replace_file
                      mv "$tmp" "$dest"
                      ;;
                  esac

                  if [ -n "$copied" ]; then
                    echo "copied ->$copied"
                  else
                    echo "$base is already up to date."
                  fi

                  # Why: docs/internals/modules/apps.md#stage-what-was-written-or-a-flake-in-a-git-worktre
                  if [ -e "$flake/.git" ]; then
                    # -C "$base", not "$flake": the copies went to whichever
                    # directory base names, and staging the root staged nothing on
                    # a hosts/<hostname> layout (#720).
                    git -C "$base" add -A -- nixarchy nixarchy-apps.nix 2>/dev/null || {
                      echo
                      echo "NOTE: could not stage the copies in $flake."
                      echo "  A flake in a git repository sees only tracked files,"
                      echo "  so the rebuild may fail with \"path does not exist\"."
                      echo "  Fix with: sudo git -C $base add -A"
                      echo
                    }
                  fi

                  # Why: docs/internals/modules/apps.md#whether-anything-in-the-flake-actually-imports-it
                  # Uncommented mentions only: a `# imports = [ ./nixarchy-apps.nix ];`
                  # left in a file used to silence this warning.
                  # Each mention is RESOLVED against the file it appears in and
                  # compared with what was just written, rather than matched by
                  # name anywhere in the flake (#734). A name match was satisfied
                  # by a STALE root-level import on a flake predating the
                  # hosts/<hostname> layout: apply wrote hosts/<name>/, nothing
                  # imported it, no warning appeared, and the app set FROZE -- the
                  # root copy kept serving the old selection, so apps enabled
                  # before the move went on working and new ones never appeared.
                  # Nothing looks broken, which is why it went unreported.
                  destreal=$(readlink -m "$dest")
                  importers=""
                  # Process substitution, not a pipe: a piped `while read` runs in
                  # a subshell and `importers` would be empty afterwards, so this
                  # would warn on every apply. Empty output is a legitimate answer
                  # here (nothing imports it) and is the safe direction to fail.
                  while IFS= read -r candidate; do
                    case "$candidate" in */nixarchy-apps.nix) continue ;; esac
                    while IFS= read -r ref; do
                      [ "$(readlink -m "$(dirname "$candidate")/$ref")" = "$destreal" ] || continue
                      importers="$importers $candidate"
                      break
                    done < <(grep -E '^[^#]*nixarchy-apps\.nix' "$candidate" |
                      grep -oE '[^[:space:]"]*nixarchy-apps\.nix')
                  done < <(grep -rlE '^[^#]*nixarchy-apps\.nix' "$flake" --include='*.nix' 2>/dev/null)

                  if [ -z "$importers" ]; then
                    echo
                    echo "WARNING: nothing in $flake imports $dest."
                    echo
                    echo "  The selection has been copied, and a rebuild will"
                    echo "  ignore it: every app you enable will look installed"
                    echo "  and never be built."
                    echo
                    echo "  Add it to this host's configuration:"
                    echo "    imports = [ ./nixarchy-apps.nix ];"
                    echo
                    echo "  The path is relative to the file you put it in, and"
                    echo "  must resolve to what apply just wrote:"
                    echo "    $dest"
                    echo
                    echo "  A root-level nixarchy-apps.nix imported from elsewhere"
                    echo "  does NOT count despite the matching name: this"
                    echo "  selection would be ignored and the old one kept (#734)."
                    echo
                  fi

                  # The offer, at the one moment somebody actually wants it
                  # (#488): the selection is copied, the switch is the next
                  # keypress, and a look before leaping costs a question.
                  #
                  # `command -v`, because nixarchy-preview ships in the omarchy
                  # package rather than in this script's runtimeInputs -- it is
                  # reached through the session PATH writeShellApplication
                  # prepends to, and on a machine without the package the offer
                  # must vanish rather than break the apply.
                  #
                  # `|| true`: a refused preflight (or a preview closed with a
                  # nonzero status) must land back at the switch question, not
                  # kill the apply under set -e.
                  # `|| reply=""` on every prompt, because EOF is not a crash.
                  #
                  # `read` returns non-zero at end of input, and under
                  # writeShellApplication's `set -e` that KILLS the script. So the
                  # moment this file grew a second prompt, `echo n | nixarchy-apply`
                  # -- one line, two reads -- started exiting 1: the first read took
                  # the "n", the second hit EOF. checks.session drives exactly that
                  # and went red on it.
                  #
                  # Treating EOF as an empty answer is also the right behaviour
                  # rather than a test accommodation: a piped or non-interactive
                  # apply should decline to switch, not die halfway through.
                  # --no-preview and --yes answer the two questions instead; EOF
                  # still declines when they are not given.
                  if [ -z "$nopreview" ] && command -v nixarchy-preview >/dev/null 2>&1; then
                    read -r -p "Preview in a VM first? [y/N] " reply || reply=""
                    case "$reply" in
                      [yY]*) nixarchy-preview || true ;;
                    esac
                  fi

                  if [ -n "$yes" ]; then
                    reply=y
                  else
                    read -r -p "Build and switch now? [y/N] " reply || reply=""
                  fi
                  case "$reply" in
                    # No sudo: nh elevates itself, and wrapping it means the
                    # elevation happens before nh can decide how to do it.
                    #
                    # The flake is passed explicitly rather than left to nh's own
                    # default. nh reads $NH_FLAKE, which plenty of people already
                    # export at whatever configuration they usually work on -- and
                    # an app selection copied into one flake then switched into
                    # another is a failure that looks like nothing happening.
                    [yY]*)
                      rc=0
                      # Why: docs/internals/modules/lessons.md#the-rebuild-asks-through-polkit
                      export NH_ELEVATION_STRATEGY="''${NH_ELEVATION_STRATEGY:-/run/wrappers/bin/pkexec}"
                      # nom draws with escape codes, unreadable in a journal or a pipe.
                      nomflag=""
                      [ -t 1 ] || nomflag=--no-nom
                      if [ -n "$seconds" ]; then
                        # The link keeps the result from garbage collection until it runs.
                        built=$pinned/result
                        nh os build ''${nomflag:+"$nomflag"} --out-link "$built" "$flake" || exit
                        system=$(readlink -f "$built")
                        if [ "$system" = "$(readlink -f /run/current-system)" ]; then
                          echo "Nothing changed: this system runs already. There is nothing to confirm."
                          exit 0
                        fi
                        answer=$(as_root ${confirm} start "$system" "$seconds" "$connection") || exit
                        if [ "$(jq -r .state <<<"$answer")" != waiting ]; then
                          echo "nixarchy-apply: the change did not stay: $answer" >&2
                          exit 1
                        fi
                        echo
                        echo "The new system runs. It goes back by itself in $within unless you confirm:"
                        echo "  nixarchy-apply --confirm     keep it (over ssh: from a new login)"
                        echo "  nixarchy-apply --undo        go back now"
                        exit 0
                      fi
                      nh os switch ''${nomflag:+"$nomflag"} "$flake" || rc=$?
                      if [ "$rc" -ne 0 ]; then
                        # The selection stays copied, so every later apply or update
                        # fails the same way until the cause is taken out. No claim
                        # about what changed: nh activates before it sets the profile
                        # and the bootloader, so a late failure leaves it switched.
                        echo
                        echo "The rebuild failed (exit $rc). The log above says where."
                        echo "  If it stopped while building, the running system is unchanged."
                        echo "  If it stopped while activating, it may be partly switched --"
                        echo "  'nixarchy rollback' lists the earlier generations to go back to."
                        echo "  What you picked is still in the selection, so the next"
                        echo "  rebuild will fail the same way until it is removed:"
                        echo "    nixarchy app remove                    take out what you just picked"
                        echo "    nh os switch $flake 2>&1 | nixarchy explain   what the error means"
                      fi
                      if [ "$rc" -eq 0 ]; then
                        PATH=/run/current-system/sw/bin:$PATH nixarchy-default-install --settle ||
                          echo "A default you chose is still pending; the next 'nixarchy apply' tries again."
                      fi
                      exit "$rc"
                      ;;
                    *) echo "Not switching. Run: nh os switch $flake" ;;
                  esac
                '';
              })

              # What the rebuild panel reads, and the only place the unit's
              # properties are turned into a state (#765 PR 5). A command rather
              # than logic in QML so tests/apply-staging.nix can run it against a
              # stubbed systemctl: a panel's state machine is the part worth
              # testing, and nothing in the suite drives QML.
              (pkgs.writeShellApplication {
                name = "nixarchy-rebuild-state";
                runtimeInputs = [ pkgs.systemd ];
                text = ''
                  # One show call, not three: a unit that finishes between two
                  # calls would otherwise report a state that never existed.
                  # Property order is systemd's, so read by key rather than line.
                  props=$(systemctl --user show \
                    -p SubState -p Result -p ExecMainStatus \
                    -p ExecMainExitTimestampMonotonic nixarchy-rebuild \
                    2>/dev/null || true)
                  get() { printf '%s\n' "$props" | sed -n "s/^$1=//p" | tail -1; }

                  sub=$(get SubState)
                  result=$(get Result)
                  code=$(get ExecMainStatus)
                  raw_code=$code
                  [ -n "$code" ] || code=0

                  # SubState, not ActiveState, for the reason nixarchy-apply gives
                  # at its own read: RemainAfterExit keeps a finished rebuild
                  # "active", and `exited` plus Result is the only pair that
                  # separates a success from a failure that already activated.
                  case "$sub" in
                    running | start | start-pre | start-post) state=running ;;
                    failed) state=failed ;;
                    exited)
                      if [ "$result" = "success" ] && [ "$code" = "0" ]; then
                        state=succeeded
                      else
                        state=failed
                      fi
                      ;;
                    *) state=idle ;;
                  esac

                  # exit is meaningless unless it failed; say 0 rather than leave
                  # the key out, so the panel never has to test for absence.
                  if [ "$state" = failed ]; then
                    case "$raw_code" in
                      "" | *[!0-9]*) code=1 ;;
                      *) while [[ $code == 0* && $code != 0 ]]; do code=''${code#0}; done ;;
                    esac
                  else
                    code=0
                  fi

                  # When it finished, so a settled result can say WHICH run it is
                  # describing (#919). The unit stays loaded across a reboot --
                  # #765 omits --collect on purpose -- so without this the bar
                  # would claim a fresh success at every login.
                  #
                  # Monotonic, not realtime: it is a clock the panel can compare
                  # against its own uptime without a timezone or a format to
                  # parse, and systemd reports 0 for a unit that has never run.
                  # Same key-absent rule as `exit`: always present, 0 when it
                  # means nothing.
                  # How long ago it finished, in whole seconds, computed HERE
                  # rather than in the panel -- the same reason the state mapping
                  # is a command (#765 PR 5): nothing in the suite drives QML, so
                  # arithmetic left there ships untested.
                  #
                  # Both clocks are systemd's monotonic one, which /proc/uptime
                  # also reports, so this needs no timezone and no date parsing
                  # and survives a clock change. -1 means "cannot say": never
                  # ran, still running, or /proc/uptime unreadable. A negative
                  # difference means the unit finished before this boot, which is
                  # exactly what the panel must not report as a fresh result.
                  finished=$(get ExecMainExitTimestampMonotonic)
                  ago=-1
                  case "$state" in
                    succeeded | failed)
                      case "$finished" in
                        "" | 0 | *[!0-9]*) ;;
                        *)
                          up=$(cut -d' ' -f1 /proc/uptime 2>/dev/null || true)
                          case "$up" in
                            "" | *[!0-9.]*) ;;
                            *) ago=$(( ''${up%%.*} - finished / 1000000 )) ;;
                          esac
                          ;;
                      esac
                      ;;
                  esac
                  [ "$ago" -ge 0 ] 2>/dev/null || ago=-1

                  # Two values from one read, and they are not interchangeable:
                  # `finishedUsec` is a STABLE id for this run, which is what the
                  # bar keys "the user has seen this result" on; `finishedAgoSec`
                  # grows with every poll and is for display only. Keying the
                  # acknowledgement on the seconds-ago would mean no result is
                  # ever acknowledged, because the number changes each time.
                  case "$finished" in
                    "" | *[!0-9]*) finished=0 ;;
                  esac
                  [ "$state" = succeeded ] || [ "$state" = failed ] || finished=0

                  printf '{"state":"%s","exit":%s,"finishedUsec":%s,"finishedAgoSec":%s}\n' \
                    "$state" "$code" "$finished" "$ago"
                '';
              })

            ]
            ++ appPackages
            ++ map lib.lowPrio (
              lib.optionals cfg.apps.retroarch.enable (
                with pkgs;
                [
                  libretro-core-info
                  libretro-shaders-slang
                  retroarch-joypad-autoconfig
                ]
              )
            );
        }
      ]
    ))
  ];
}
