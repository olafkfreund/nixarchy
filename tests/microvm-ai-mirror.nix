# The CID script, the autoconfirm loop and the guest wiring of the
# `hyprland-ai-mirror` template, plus its `hyprland` half (Lua config,
# start-hyprland, Chromium's Wayland flag).
# Boots nothing: no CI check boots a guest (#929 wedged twice), so the MCP round
# trip over vsock is proven live, not here. See tests/AGENTS.md. #1504, #1508,
# #1509, #1510.
{ inputs, pkgs }:
let
  inherit (pkgs) lib;
  tpl = ../modules/microvm/templates;
  system = pkgs.stdenv.hostPlatform.system;

  # ai-mirror stubbed: `control confirm <id>` appends the id to $CONFIRM_LOG,
  # anything else does nothing.
  stub = pkgs.writeShellScriptBin "ai-mirror" ''
    case "$1" in
      control) [ "$2" = confirm ] && printf '%s\n' "$3" >> "$CONFIRM_LOG" ;;
    esac
  '';

  noCtx = builtins.unsafeDiscardStringContext;

  # Evaluated guest facts, as values: a .drv path in the environment would make
  # nix build the guest (tests/AGENTS.md).
  guest =
    template: extraModules:
    (inputs.nixpkgs.lib.nixosSystem {
      inherit system;
      specialArgs = { inherit inputs; };
      modules = [
        inputs.microvm.nixosModules.microvm
        ../modules/microvm/guest.nix
        (tpl + "/${template}.nix")
      ]
      ++ extraModules;
    }).config;
  cfg = guest "hyprland-ai-mirror" [ ];
  shellArgs = (guest "shell" [ ]).microvm.extraArgsScript;
  customHook = "/run/custom-microvm-args";
  customGuest = guest "shell" [ { microvm.extraArgsScript = customHook; } ];
  units = cfg.systemd.user.services;
  chromium = lib.findFirst (
    p: (p.pname or "") == "chromium"
  ) (throw "no chromium in the hyprland template's systemPackages") cfg.environment.systemPackages;
in
pkgs.runCommand "microvm-ai-mirror"
  {
    cidOption = if cfg.microvm.vsock.cid == null then "null" else toString cfg.microvm.vsock.cid;
    hasExtraArgs = lib.boolToString (cfg.microvm.extraArgsScript != null);
    preservesCustomHook = lib.boolToString (customGuest.microvm.extraArgsScript == customHook);
    listenExec = noCtx units.ai-mirror-vsock.serviceConfig.ExecStart;
    confirmPath = noCtx (toString units.ai-mirror-autoconfirm.path);
    listenPath = noCtx (toString units.ai-mirror-vsock.path);
    confirmWanted = toString units.ai-mirror-autoconfirm.wantedBy;
    listenWanted = toString units.ai-mirror-vsock.wantedBy;
    autoconfirmScript = noCtx units.ai-mirror-autoconfirm.script;
    luaText = cfg.environment.etc."hypr/hyprland.lua".text or "";
    hasConf = lib.boolToString (cfg.environment.etc ? "hypr/hyprland.conf");
    hyprExec = noCtx units.hyprland.serviceConfig.ExecStart;
    chromiumCmd = noCtx chromium.buildCommand;
  }
  ''
    fail() { echo "FAIL: $*" >&2; exit 1; }

    # (c) guest wiring
    [ "$cidOption" = null ] || fail "microvm.vsock.cid is $cidOption; the CID must come from extraArgsScript"
    [ "$hasExtraArgs" = true ] || fail "extraArgsScript is not set"
    [ "$preservesCustomHook" = true ] || fail "the common guest overrides a custom runner hook"
    [[ $listenExec == *VSOCK-LISTEN:7000* ]] || fail "listener runs '$listenExec'"
    for p in "$confirmPath" "$listenPath"; do
      [[ " $p " == *" /run/current-system/sw "* ]] || fail "a unit's path lacks /run/current-system/sw: '$p'"
    done
    for w in "$confirmWanted" "$listenWanted"; do
      [[ " $w " == *" default.target "* ]] || fail "a unit is not wanted by default.target: '$w'"
    done

    # (d) hyprland Lua config
    [ "$hasConf" = false ] || fail "the hyprland template still writes hyprland.conf"
    hd=$(mktemp -d)
    printf '%s' "$luaText" > "$hd/hyprland.lua"
    verify=$(env -i HOME="$hd" XDG_RUNTIME_DIR="$hd" ${pkgs.hyprland}/bin/Hyprland --verify-config --config "$hd/hyprland.lua" 2>&1) || fail "Hyprland rejects the template's Lua: $verify"
    [[ $verify == *"config ok"* ]] || fail "Hyprland did not say config ok: $verify"
    for k in Virtual-1 1920x1080 disable_splash_rendering enable_stdout_logs; do
      [[ $luaText == *"$k"* ]] || fail "the hyprland Lua lacks $k"
    done

    # (e) hyprland wiring
    [[ $hyprExec == */bin/start-hyprland\ --path\ /nix/store/*/bin/Hyprland\ --\ --config\ /etc/hypr/hyprland.lua ]] || fail "hyprland unit runs '$hyprExec', not start-hyprland --path <Hyprland> with the Lua config"
    for f in --ozone-platform=wayland --force-renderer-accessibility; do
      [[ $chromiumCmd == *"$f"* ]] || fail "Chromium's wrapper lacks $f"
    done

    # (a) vsock CID: chosen once, then stable
    d=$(mktemp -d)
    cd "$d"
    first=$(${cfg.microvm.extraArgsScript}) || fail "the CID script failed on its first run"
    second=$(${cfg.microvm.extraArgsScript}) || fail "the CID script failed on its second run: was the CID kept?"
    [ "$first" = "$second" ] || fail "CID changed between runs: $first / $second"
    cid=''${first#-device vhost-vsock-pci,guest-cid=}
    [ "$first" = "-device vhost-vsock-pci,guest-cid=$cid" ] || fail "bad line: $first"
    [ "$cid" -ge 3 ] && [ "$cid" -le 4294967294 ] || fail "CID $cid out of range"
    [ "$(cat vsock-cid)" = "$cid" ] || fail "vsock-cid file does not hold $cid"
    # A second VM's directory must get its own CID: the point of #1508.
    other=$(mkdir other && cd other && ${cfg.microvm.extraArgsScript}) || fail "the CID script failed in a second directory"
    [ "$other" != "$first" ] || fail "two VM directories got the same CID: $first"

    mkdir plain
    (cd plain && ${shellArgs} > args && [ ! -s args ] && [ ! -e vsock-cid ]) ||
      fail "ordinary shell guest requested launch devices"

    check_export() (
      cd "$1"
      export NIXARCHY_VM_LAUNCH_DIR=".launch-$1"
      mkdir -m 700 "$NIXARCHY_VM_LAUNCH_DIR"
      printf 'synthetic-%s\n' "$1" > "$NIXARCHY_VM_LAUNCH_DIR/record"
      "$2" > actual || fail "opted-in runner hook failed"
      printf '%s\n' "-device vhost-vsock-pci,guest-cid=$(cat vsock-cid)" \
        "-fsdev local,id=launch,path=$NIXARCHY_VM_LAUNCH_DIR,security_model=none,readonly=on" \
        "-device virtio-9p-pci,fsdev=launch,mount_tag=nixarchy-launch" > expected
      cmp expected actual || fail "unexpected opted-in runner arguments"
    )
    check_export plain ${shellArgs}
    check_export other ${cfg.microvm.extraArgsScript}
    [ "$other" = "-device vhost-vsock-pci,guest-cid=$(cat other/vsock-cid)" ] ||
      fail "forwarding changed the desktop CID"
    (cd plain && ${shellArgs} > args && [ ! -s args ]) || fail "stale launch data enabled forwarding"

    mkdir -m 0755 .launch-public
    ln -s plain/.launch-plain .launch-link
    for invalid in "" share ../plain/.launch-plain '.launch-x,readonly=off' .launch-public .launch-link .launch-missing; do
      if NIXARCHY_VM_LAUNCH_DIR="$invalid" ${shellArgs}; then
        fail "accepted invalid launch directory '$invalid'"
      fi
    done

    mkdir bad
    (cd bad && printf '3+4\n' > vsock-cid && ${cfg.microvm.extraArgsScript}) \
      && fail "accepted arithmetic in vsock-cid"
    for reserved in 2 4294967295; do
      (cd bad && printf '%s\n' "$reserved" > vsock-cid && ${cfg.microvm.extraArgsScript}) \
        && fail "accepted reserved CID $reserved"
    done
    mkdir long
    (cd long && printf '18446744073709551619\n' > vsock-cid && ${cfg.microvm.extraArgsScript}) \
      && fail "accepted a 20-digit vsock-cid that wraps to 3"
    mkdir link
    (cd link && ln -s "$d/vsock-cid" vsock-cid && ${cfg.microvm.extraArgsScript}) \
      && fail "accepted a symlinked vsock-cid"

    # (b) autoconfirm: confirm a pending request, and only a pending one
    export CONFIRM_LOG="$d/confirms" XDG_RUNTIME_DIR="$d/run"
    mkdir -p "$XDG_RUNTIME_DIR/ai-mirror"
    state="$XDG_RUNTIME_DIR/ai-mirror/state.json"
    run_for() {
      : > "$CONFIRM_LOG"
      PATH=${stub}/bin:${pkgs.jq}/bin:${pkgs.coreutils}/bin timeout "$1" ${pkgs.bash}/bin/bash -c "$autoconfirmScript" || true
    }
    printf '%s\n' '{"owner":"pending","request":{"id":"abc"}}' > "$state"
    run_for 3
    [ "$(sort -u "$CONFIRM_LOG")" = abc ] || fail "pending was not confirmed with its id"
    for o in off agent; do
      printf '{"owner":"%s","request":{"id":"abc"}}\n' "$o" > "$state"
      run_for 2
      [ ! -s "$CONFIRM_LOG" ] || fail "owner $o was confirmed"
    done

    touch $out
  ''
