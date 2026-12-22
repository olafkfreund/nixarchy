{
  pkgs,
  vm,
  omarchy,
  omarchy-phone,
}:
# Edge's Phone (#2351): the app brings what `omarchy phone` and its launchers
# need, and installs nothing on an Omarchy without Phone. What the server does on
# an Android phone is not covered: no emulator here is free or light enough.
let
  inherit (pkgs) lib;
  extend =
    names:
    vm.extendModules {
      modules = [
        {
          programs.nixarchy.apps = lib.genAttrs names (_: {
            enable = true;
          });
        }
      ];
    };
  enabled = extend [ "phone" ];
  installs = c: lib.any (p: (p.name or "") == "omarchy-phone") c.config.environment.systemPackages;
  warnings = c: lib.length (lib.filter (lib.hasInfix "phone.enable") c.config.warnings);
  # The generated row's dim test. The two substitutions are MenuModel.js's own.
  disabled = pkgs.writeText "disabled.py" ''
    import json, re, sys
    raw = re.sub(r"^\s*//[^\n]*(\n|$)", "", open(sys.argv[1]).read(), flags=re.M)
    print(json.loads(re.sub(r",(\s*[}\]])", r"\1", raw))["install.phone"]["disabled"])
  '';
in
pkgs.runCommand "nixarchy-phone"
  {
    nativeBuildInputs = [ pkgs.python3 ];
    hasPhone = lib.boolToString omarchy.hasPhone;
    menu = vm.config.environment.etc."nixarchy/omarchy-menu.jsonc".source;
    installed = lib.boolToString (installs enabled);
    warned = toString (warnings enabled);
    quiet = toString (warnings vm);
  }
  ''
    fail() { echo "FAIL: $*" >&2; exit 1; }
    app=${omarchy-phone} tree=${omarchy}/share/omarchy
    export HOME=$PWD/home OMARCHY_PATH=$tree
    mkdir -p "$HOME" stub

    # The flag against the shipped tree: read wrong, it would skip the rest here.
    if [ -e "$tree/bin/omarchy-launch-phone" ]; then ships=true; else ships=false; fi
    [ "$hasPhone" = "$ships" ] || fail "hasPhone=$hasPhone, but the tree shipping omarchy-launch-phone is $ships"

    # ---- the option ----
    [ "$quiet" = 0 ] || fail "the vm warns about Phone without enabling it"
    [ "$installed" = "$hasPhone" ] || fail "hasPhone=$hasPhone but enabling Phone gave installed=$installed"
    if [ "$hasPhone" = true ]; then want=0; else want=1; fi
    [ "$warned" = "$want" ] || fail "hasPhone=$hasPhone: $warned warnings, wanted $want"

    # ---- the bundle ----
    for c in scrcpy adb omarchy-android-control; do
      [ -x "$app/bin/$c" ] || fail "the bundle has no $c"
    done
    dex=$("$app/bin/omarchy-android-control")
    [ "$(head -c 3 "$dex")" = dex ] || fail "$dex is not a dex"

    if [ "$hasPhone" != true ]; then
      echo "this Omarchy has no Phone: the option warns and installs nothing"
      touch $out
      exit 0
    fi

    # ---- the menu row dims for the app, and not for scrcpy or adb alone ----
    python3 ${disabled} "$menu" > disabled.sh
    dims() { PATH=$1:${lib.makeBinPath [ pkgs.gnugrep ]} ${pkgs.runtimeShell} disabled.sh 2>/dev/null; }
    if dims ${pkgs.scrcpy}/bin:${pkgs.android-tools}/bin; then
      cat disabled.sh; fail "Install > Phone dims with only scrcpy and adb installed"
    fi
    dims "$app/bin" || { cat disabled.sh; fail "Install > Phone does not dim with the app installed"; }

    # ---- upstream's installer, with plain scrcpy and then with the bundle ----
    for c in omarchy-setup-phone omarchy-launch-phone update-desktop-database; do
      printf '#!${pkgs.runtimeShell}\n' > stub/$c
      chmod +x stub/$c
    done
    base=$PWD/stub:$tree/bin:$PATH
    if PATH=${pkgs.scrcpy}/bin:$base omarchy-pkg-add scrcpy omarchy-android-control > refused.log 2>&1; then
      cat refused.log; fail "omarchy-pkg-add found the server with only scrcpy installed"
    fi
    grep -q 'nixarchy-app-enable phone' refused.log || { cat refused.log; fail "the refusal does not name the app"; }
    PATH=$app/bin:$base omarchy-install-phone || fail "upstream's installer stops with Phone enabled"
    n=0
    for f in "$HOME"/.local/share/applications/*.desktop; do
      diff "$f" "$app/share/applications/''${f##*/}" || fail "''${f##*/} is not the entry upstream writes"
      n=$((n + 1))
    done
    [ "$n" = 3 ] || fail "upstream writes $n entries, wanted 3"

    # ---- omarchy phone ----
    # The default, so with nothing in the environment naming another file.
    unset OMARCHY_PHONE_SERVER
    server=$(PYTHONPATH=$tree/default/phone python3 -c 'from omarchy_phone.device import server_dex; print(server_dex())')
    [ -f "$server" ] || fail "omarchy phone looks for its server at $server, which does not exist"
    [ "$server" = "$dex" ] || fail "omarchy phone uses $server, the bundle names $dex"

    printf '#!${pkgs.runtimeShell}\necho "List of devices attached"\n' > stub/adb
    chmod +x stub/adb
    if PATH=$base "$tree/bin/omarchy-phone-status" > status.log 2>&1; then
      cat status.log; fail "omarchy phone status passed with no phone"
    fi
    cat status.log
    grep -q 'No phone is connected' status.log || fail "omarchy phone status does not say that no phone is connected"
    touch $out
  ''
