{ inputs, pkgs }:
# Every menu row's action, against the subcommands the CLI it invokes has.
#
# The case: "trigger.vm.new" ran `nixarchy-vm new`. There is no `new` -- the
# verb is `create` -- so the row printed
#
#   nixarchy-vm: unknown subcommand 'new'
#
# and closed the terminal. It shipped, and a tester found it, because the
# action had been written to match the menu KEY (trigger.vm.new) rather than
# the CLI. Its siblings work only by coincidence: run, stop and rm happen to
# be spelled the same on both sides.
#
# Nothing here could have caught it. The group is gated on `nixarchy-vm
# --check`, which is `exit 0` and says nothing about any verb; the VM tests
# call `nixarchy-vm create` directly, spelling it correctly and never reading
# the menu; and a menu action is a string in a Nix attrset, which evaluation
# does not validate. Sibling of tests/doc-options.nix: text that names a real
# thing is a claim, and a claim gets checked.
#
# Read from the GENERATED menu rather than from modules/apps.nix, because that
# is the file the desktop executes, it is where the box template rows exist at
# all (they are produced by a mapAttrs' and have no source line of their own),
# and a bug in the generator is as capable of breaking a row as a typo is.
let
  system = pkgs.stdenv.hostPlatform.system;

  # reference, plus boxes -- the box group is gated on services.boxes.enable
  # and would otherwise contribute no rows, quietly halving what is checked.
  eval = inputs.self.nixosConfigurations.reference.extendModules {
    modules = [
      {
        programs.nixarchy.services.boxes.enable = true;
        # Same reason as boxes: the Dev environments row and its panel exist
        # only where devenv is, so without this the row contributes nothing
        # and the plugin-row floor below would be checking one row less (#802).
        programs.nixarchy.services.devenv.enable = true;
      }
    ];
  };

  menu = eval.config.environment.etc."nixarchy/omarchy-menu.jsonc".source;

  vmcli = inputs.self.packages.${system}.nixarchy-vm;
  secretcli = inputs.self.packages.${system}.nixarchy-secret;

  # nixarchy-channel ships in the omarchy tree rather than as its own package,
  # so it is reached through the built tree the same way the menu reaches it.
  omarchyPkg = (inputs.self.lib.overlayPkgs pkgs).omarchy;

  # Every plugin Home Manager installs on this machine, by source. A row that
  # names a plugin id is checked against these manifests (#766): attribute
  # names are free, so the id has to come from the manifest itself.
  pluginSources = pkgs.lib.concatMap (
    u: pkgs.lib.mapAttrsToList (_: p: "${p.src}") u.programs.nixarchy.plugins
  ) (builtins.attrValues eval.config.home-manager.users);

  # The herdr widget as installed, and the herdr it drives (#771). Its script
  # is upstream's and herdr is nixpkgs', so a bump on either side can rename a
  # subcommand out from under the other -- and the widget would only say
  # "error" in the bar.
  herdrSrc =
    (builtins.head (builtins.attrValues eval.config.home-manager.users))
    .programs.nixarchy.defaultPluginSet.herdr.src;

  # The MicroVMs panel as installed (#766). It drives nixarchy-vm through
  # argv arrays in Model.js, so those are the calls this CLI has to accept.
  microvmSrc =
    (builtins.head (builtins.attrValues eval.config.home-manager.users))
    .programs.nixarchy.defaultPluginSet.microvm.src;
in
pkgs.runCommand "nixarchy-menu-verbs"
  {
    nativeBuildInputs = [
      pkgs.gnugrep
      pkgs.gnused
      pkgs.jq
      pkgs.python3
    ];
  }
  ''
    set -euo pipefail

    # The verbs each CLI accepts, read out of the shipped script's own case
    # block -- the built artifact, not the repo source, so a build that mangles
    # the dispatch is caught too.
    # Two `case` shapes, because both are in use: most of these scripts
    # dispatch on "$1" directly, and nixarchy-channel assigns it to $target
    # first. Verified that adding the second address left nixarchy-vm and
    # the retired nixarchy-box's verb lists byte-identical (10 each) -- a helper that
    # claims to read "the shipped script's own case block" should not be
    # silently blind to a script that writes it the other way.
    #
    # The character class allows spaces so `"" | stable | unstable)` parses;
    # the `tr -d ' '` below already removes them.
    # `|| true` on the pipeline, paired with the floor below. Without it an
    # unparseable dispatch makes `grep -oE` match nothing, exit 1, and take
    # the whole check down under `set -e` BEFORE a single line is printed --
    # so the reader gets "builder failed with exit code 1" and an empty
    # `nix log`. That is a correct red for an unreadable reason, and it cost
    # six rounds of diagnosis on #1016. Empty is now a value the floor can
    # describe rather than a death.
    verbs_from() {
      grep -oE '^[[:space:]]*[-a-z|"[:space:]]+\)' \
        | tr -d ' )"' \
        | tr '|' '\n' \
        | grep -vE '^\*?$' \
        | sort -u || true
    }
    verbs_of() {
      sed -n -e '/case "''${1:-}" in/,/^ *esac/p' \
             -e '/case "$target" in/,/^ *esac/p' "$1" | verbs_from
    }

    verbs_of ${vmcli}/bin/nixarchy-vm   > vm-verbs
    verbs_of ${secretcli}/bin/nixarchy-secret > secret-verbs
    verbs_of ${omarchyPkg}/share/omarchy/bin/nixarchy-channel > channel-verbs
    # `nixarchy-channel omarchy <verb>` is dispatched by an `if` on "$1", ahead
    # of the nixpkgs case above, and has a case of its own on "$o_target".
    # Reading it separately keeps `nixarchy-channel unstable` from passing as an
    # Omarchy channel. `omarchy` itself is a verb of the first list only if that
    # dispatch is really there, so deleting it turns the rows red.
    sed -n -e '/case "$o_target" in/,/^ *esac/p' \
      ${omarchyPkg}/share/omarchy/bin/nixarchy-channel | verbs_from | grep -vx rc > omarchy-channel-verbs || true
    if grep -qF '"''${1:-}" = omarchy' ${omarchyPkg}/share/omarchy/bin/nixarchy-channel; then
      echo omarchy >> channel-verbs
    fi
    for m in ${pkgs.lib.escapeShellArgs pluginSources}; do
      jq -r .id "$m/manifest.json"
    done | sort -u > plugin-ids

    echo "nixarchy-vm accepts:  $(tr '\n' ' ' < vm-verbs)"
    echo "nixarchy-secret accepts: $(tr '\n' ' ' < secret-verbs)"
    echo "nixarchy-channel accepts: $(tr '\n' ' ' < channel-verbs)"
    echo "nixarchy-channel omarchy accepts: $(tr '\n' ' ' < omarchy-channel-verbs)"
    echo "installed plugin ids: $(tr '\n' ' ' < plugin-ids)"

    # Said out loud rather than left to `test`. A bare `test` that fails
    # prints NOTHING, so the whole check exits 1 with no reason given and the
    # reader gets "builder failed with exit code 1" against a file about menu
    # rows -- when the cause is a CLI whose dispatch stopped being parseable.
    # That cost four rounds of diagnosis on #1016.
    floor() { # floor <list> <minimum> <cli>
      local n
      n=$(wc -l < "$1")
      [ "$n" -ge "$2" ] && return 0
      echo "ERROR: $3 yielded $n verbs, expected at least $2." >&2
      echo "  verbs_of reads a dispatch by sed-ing for one literal line." >&2
      echo "  A command spelled any other way yields an EMPTY list, and scan" >&2
      echo "  only reports a verb absent from a NON-empty one -- so every" >&2
      echo "  menu row naming $3 would pass unchecked." >&2
      exit 1
    }

    # A floor. An empty verb list makes every row below pass, turning "the
    # dispatch stopped parsing" into a green check -- the exact shape of failure
    # this file exists to reject.
    floor vm-verbs 5 nixarchy-vm
    # new, edit, list, where, copy, remove -- plus the three help spellings.
    floor secret-verbs 6 nixarchy-secret
    # Two: stable and unstable. `rc` and `dev` are pacman repositories with no
    # NixOS meaning and stay out of the menu, so this floor is 2 and not 4.
    floor channel-verbs 2 nixarchy-channel
    # stable, edge, dev, rc, --current, -h, --help, and the empty report.
    floor omarchy-channel-verbs 4 "nixarchy-channel omarchy"

    fail=0
    checked=0

    # Both spellings, because both are in use: the vm rows call `nixarchy-vm
    # <verb>` and the secret rows go through the top-level `nixarchy secret
    # <verb>`.
    #
    # The box rows had both spellings too, until #801 retired the CLI. The
    # Boxes row is `nixarchy-plugin nixarchy.distrobox` now, checked by the
    # plugin-id scan below and by the floor that names Boxes -- so the row is
    # still covered; what went is a verb list for a command that no longer
    # exists.
    scan() {
      local pattern="$1" field="$2" cli="$3" list="$4"
      while read -r verb; do
        [ -n "$verb" ] || continue
        checked=$((checked + 1))
        if ! grep -qx -- "$verb" "$list"; then
          echo "ERROR: a menu row runs '$cli $verb', which $cli does not accept" >&2
          echo "       it accepts: $(tr '\n' ' ' < "$list")" >&2
          fail=1
        fi
      done < <(grep -oE "$pattern" ${menu} | awk "{print \$$field}" | sort -u)
    }

    scan '\bnixarchy-vm +[-a-z]+'      2 nixarchy-vm  vm-verbs
    scan '\bnixarchy +vm +[-a-z]+'     3 nixarchy-vm  vm-verbs

    # The Secrets group (#611/#612). Four rows, added with the rows rather
    # than after one of them breaks -- `nixarchy-vm new`, the row this file
    # exists about, was a verb that did not exist and a tester found it.
    scan '\bnixarchy-secret +[-a-z]+'  2 nixarchy-secret secret-verbs
    scan '\bnixarchy +secret +[-a-z]+' 3 nixarchy-secret secret-verbs

    # The channel rows (#529). Added with the rows themselves rather than
    # after the first one breaks, because the row this file was written about
    # -- `nixarchy-vm new`, a verb that does not exist -- shipped and was
    # found by a tester.
    scan '\bnixarchy-channel +[-a-z]+'  2 nixarchy-channel channel-verbs
    scan '\bnixarchy +channel +[-a-z]+' 3 nixarchy-channel channel-verbs
    scan '\bnixarchy-channel +omarchy +[-a-z]+' 3 "nixarchy-channel omarchy" omarchy-channel-verbs

    # The two groups, and what each row runs. A scan above proves every verb
    # exists; it cannot prove the edge row runs the Omarchy command rather than
    # the nixpkgs one, which is the mix-up the split invites. Read from the
    # generated menu, not the source, so a generator that blanks a key is seen.
    # The file opens with // comment lines, which is not JSON.
    row() { sed '/^\/\//d' ${menu} | jq -r --arg id "$1" --arg k "$2" '.[$id][$k] // ""'; }
    upstream_menu=${omarchyPkg}/share/omarchy/default/omarchy/omarchy-menu.jsonc
    for id in setup.region.edition.global setup.region.edition.cn install.style.font.maple appearance.font.install.maple update.process.browser; do
      if grep -Fq "\"$id\":" "$upstream_menu"; then
        if [ "$(row "$id" disabled)" != true ] || [ "$(row "$id" action)" != true ]; then
          echo "ERROR: $id must be disabled and inert when summoned directly" >&2
          fail=1
        fi
      elif [ -n "$(row "$id" disabled)$(row "$id" action)" ]; then
        echo "ERROR: $id appeared on a pin without the upstream row" >&2
        fail=1
      fi
    done
    for c in stable edge dev; do
      a=$(row "update.channel.$c" action)
      case "$a" in
        *"nixarchy-channel omarchy $c"*) ;;
        *) echo "ERROR: update.channel.$c runs '$a', not 'nixarchy-channel omarchy $c'" >&2; fail=1 ;;
      esac
    done
    for c in stable unstable; do
      a=$(row "update.nixpkgs.$c" action)
      case "$a" in
        *"nixarchy-channel $c"*) ;;
        *) echo "ERROR: update.nixpkgs.$c runs '$a', not 'nixarchy-channel $c'" >&2; fail=1 ;;
      esac
    done
    for id in update.channel.stable update.channel.edge update.channel.dev \
              update.nixpkgs.stable update.nixpkgs.unstable; do
      if [ -z "$(row "$id" checked)" ]; then
        echo "ERROR: $id has no check mark; the menu would not show which channel is active" >&2
        fail=1
      fi
      checked=$((checked + 1))
    done

    # The plugin rows (#766): a row opening a plugin that is not installed
    # does nothing at all, so each id has to be one this machine installs.
    scan '\bnixarchy-plugin +[a-z][-a-z.]*'               2 nixarchy-plugin plugin-ids
    scan '\bnixarchy-plugin +--enabled +[a-z][-a-z.]*'    3 nixarchy-plugin plugin-ids
    pluginrows=$(grep -coE '\bnixarchy-plugin +[a-z][-a-z.]*' ${menu} || true)
    # A floor, so that "every plugin row vanished" is not a silent pass. Eleven
    # rows ship today; the ids are NOT listed here, on purpose. This line used
    # to name nine of them in prose, and two panels were added -- Flatpak &
    # Snap (#910) and the Plugin Browser (#913) -- without either the number or
    # the prose moving. Nothing went red, because the floor is a minimum: the
    # guard kept passing while its own description of what it guarded was two
    # rows out of date, which is section 4's hand-maintained list failing open.
    #
    # So the number is the only thing maintained by hand -- once, in `floor`,
    # because the first version of this fix wrote it twice and the message
    # promptly disagreed with the test it described -- and the message prints
    # the ids actually found rather than a list that can rot away from them.
    #
    # Eleven rows, twelve installed plugins: olafkfreund.ai-mirror has no
    # menu row and is not meant to have one (#773 -- it is connected to no
    # agent by default). So the two numbers are not supposed to match, and
    # deriving this floor from the installed ids would assert something
    # false.
    floor=11
    test "$pluginrows" -ge "$floor" || {
      echo "ERROR: $pluginrows menu rows open a nixarchy plugin, expected at least $floor" >&2
      echo "       found:" >&2
      grep -oE '\bnixarchy-plugin +[a-z][-a-z.]*' ${menu} |
        sed 's/.*nixarchy-plugin  *//' | sort -u | sed 's/^/         /' >&2
      exit 1
    }

    # MicroVMs (#766): the Sandbox rows are the panel now, so the verbs that
    # matter are the ones its Model.js runs, as `"nixarchy-vm", "<verb>"`.
    vmcalls=0
    while read -r verb; do
      vmcalls=$((vmcalls + 1))
      grep -qx -- "$verb" vm-verbs || {
        echo "ERROR: the MicroVMs plugin calls nixarchy-vm '$verb', which it does not accept" >&2
        echo "       it accepts: $(tr '\n' ' ' < vm-verbs)" >&2
        fail=1
      }
    done < <(grep -hoE '"nixarchy-vm", *"[-a-z]+"' ${microvmSrc}/Model.js \
               | grep -oE '"[-a-z]+"$' | tr -d '"' | sort -u)
    # list, templates, help, console, run, stop, rm, create, set-template.
    test "$vmcalls" -ge 7 || {
      echo "ERROR: found $vmcalls nixarchy-vm calls in the MicroVMs plugin, expected 7" >&2
      exit 1
    }
    echo "nixarchy-vm verbs the MicroVMs panel runs: $vmcalls, all accepted"

    # herdr (#771): every `<level> <sub>` herdr-sessions sends, spelled either
    # `herdr ...`, through its `"''${base[@]}"` array or added to one (`cmd+=(agent
    # explain`), must be a subcommand
    # the pinned herdr lists under that level, and its two flags must be in
    # the top-level usage. A floor, because a pattern that stopped matching
    # would check nothing and pass. Comments and messages also say "herdr config
    # of ..." and are left out (#2492).
    export HOME=$TMPDIR
    herdrcalls=0
    while read -r level sub; do
      herdrcalls=$((herdrcalls + 1))
      ${pkgs.herdr}/bin/herdr "$level" --help 2>&1 \
        | sed -n '/^Commands:/,/^$/p' | awk '{print $1}' | grep -qx -- "$sub" || {
        echo "ERROR: herdr-sessions runs 'herdr $level $sub', which herdr ${pkgs.herdr.version} does not list" >&2
        fail=1
      }
    done < <(grep -vE '^ *(#|printf )' ${herdrSrc}/bin/herdr-sessions \
             | grep -oE '(\bherdr +|"\$\{base\[@\]\}" +|\+=\()(session|api|agent|machine|config) +[a-z-]+' \
             | sed -E 's/.*[ (]([a-z]+) +([a-z-]+)$/\1 \2/' | sort -u)
    test "$herdrcalls" -ge 10 || {
      echo "ERROR: found $herdrcalls herdr subcommands in herdr-sessions, expected 10" >&2
      exit 1
    }
    # Captured first: under pipefail, `herdr --help | grep -q` fails whenever
    # grep matches early and herdr takes the SIGPIPE (tests/AGENTS.md).
    herdrusage=$(${pkgs.herdr}/bin/herdr --help 2>&1)
    for flag in --session --remote; do
      grep -q -- "herdr $flag " <<<"$herdrusage" || {
        echo "ERROR: herdr ${pkgs.herdr.version} no longer takes $flag, which herdr-sessions uses" >&2
        fail=1
      }
    done
    echo "herdr subcommands the widget sends: $herdrcalls, all in herdr ${pkgs.herdr.version}"

    # The second floor: if the menu stopped carrying these rows, every scan
    # above would run zero times and the check would pass having read nothing.
    echo "menu verbs checked: $checked"
    test "$checked" -ge 12

    # And the Secrets group specifically. The floor above is a sum, so losing
    # every secret row would drop it from 16 to 12 and still pass -- which is
    # the "a loop that iterated nothing" shape this file already guards
    # against for the CLIs.
    secretrows=$(grep -coE '\bnixarchy-secret +[-a-z]+' ${menu} || true)
    test "$secretrows" -ge 3 || {
      echo "ERROR: the menu has $secretrows Secrets rows; the group is gone" >&2
      exit 1
    }

    # The Default Menu switch (#1283): each row runs the verb that puts its own
    # menu in charge, and says which one is on. Swapped actions would make a
    # row turn on the menu it is not labelled with.
    rows=$(grep -v '^[[:space:]]*//' ${menu})
    row() { jq -r --arg id "$1" --arg k "$2" '.[$id][$k] // ""' <<<"$rows"; }
    test "$(row setup.default.menu.omarchy action)" = "omarchy-plugin-disable nixarchy.menu" || {
      echo "ERROR: setup.default.menu.omarchy does not run omarchy-plugin-disable nixarchy.menu" >&2
      fail=1
    }
    # Enable, then the enabled-once marker the hook's restore needs (#1283).
    nix_action=$(row setup.default.menu.nixarchy action)
    case "$nix_action" in
      "omarchy-plugin-enable nixarchy.menu && "*enabled-once*'echo omarchy.menu > '*) ;;
      *) false ;;
    esac || {
      echo "ERROR: setup.default.menu.nixarchy does not enable nixarchy.menu and record its marker: $nix_action" >&2
      fail=1
    }
    # Exact, so swapping the two check marks cannot pass.
    test "$(row setup.default.menu.omarchy checked)" = '! nixarchy-plugin --enabled nixarchy.menu' || {
      echo "ERROR: setup.default.menu.omarchy is not checked when nixarchy-menu is off" >&2
      fail=1
    }
    test "$(row setup.default.menu.nixarchy checked)" = 'nixarchy-plugin --enabled nixarchy.menu' || {
      echo "ERROR: setup.default.menu.nixarchy is not checked when nixarchy-menu is on" >&2
      fail=1
    }

    # #1302: every row reachable by browsing, every shared alias pinned.
    # The rules are proved to fire on copies of this menu before the real
    # run, so a rule that stops firing fails every build (tests/AGENTS.md).
    sed '/^\/\//d' ${menu} > menu.json
    tree_selftest() {
      jq "$1" menu.json > broken.json
      if python3 -I ${./menu-tree.py} broken.json 2> tree.err; then
        echo "ERROR: menu-tree.py passed a menu with $2 ($1)" >&2
        exit 1
      fi
      grep -qF "$3" tree.err || {
        echo "ERROR: menu-tree.py failed on $2 without saying '$3':" >&2
        cat tree.err >&2
        exit 1
      }
    }
    tree_selftest '.["update.bootloader"] = {when:"false",action:"omarchy-update-secure-bootloader"}' "the hidden migration" \
      "Arch bootloader migration reachable: update.bootloader"
    tree_selftest '.["update.bootShortcut"] = {action:"omarchy update secure bootloader"}' "a shortcut to the migration" \
      "Arch bootloader migration reachable: update.bootShortcut"
    tree_selftest 'del(.["install.flatpak"])' "an orphan" \
      "orphan: install.flatpak.geforce-now"
    tree_selftest 'del(.["system.recovery.home-backup.restore"].parent)' "a row under an action" \
      "under an action: system.recovery.home-backup.restore"
    tree_selftest '.["trigger.ask.backup"].aliases += ["backup"]' "an unpinned shared alias" \
      "alias backup:"
    tree_selftest 'del(.nixarchy) + {nixarchy: .nixarchy}' "the folder moved to the end" \
      "root order: nixarchy is not directly after trigger"
    tree_selftest 'del(.["trigger.herdr"].parent)' "a folder row without its parent" \
      "nixarchy folder: trigger.herdr has parent trigger"
    python3 -I ${./menu-tree.py} ${menu} || fail=1

    test "$fail" -eq 0
    echo "every menu row names a subcommand its CLI has"
    touch $out
  ''
