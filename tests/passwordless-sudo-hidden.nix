{
  inputs,
  pkgs,
  omarchy,
}:
# #1385: sudo is configuration on NixOS, so quattro's passwordless-sudo toggle
# is hidden in the menu (all channels) and in the bar (edge, where the
# indicator and its manifest option exist). Each file-based assertion applies
# only where the file exists, so main passes on the menu row alone.
let
  # The generated menu, as menu-verbs.nix reads it.
  menu =
    inputs.self.nixosConfigurations.reference.config.environment.etc."nixarchy/omarchy-menu.jsonc".source;
in
pkgs.runCommand "nixarchy-passwordless-sudo-hidden" { nativeBuildInputs = [ pkgs.jq ]; } ''
  set -euo pipefail
  shell=${omarchy}/share/omarchy/shell/plugins/bar

  qml=$shell/indicators/PasswordlessSudo.qml
  if [ -e "$qml" ]; then
    if ! grep -qF 'visible: false;' "$qml"; then
      echo "PasswordlessSudo.qml is not hidden: no 'visible: false;' (#1385)" >&2
      exit 1
    fi
    first=$(sed -n '/function refresh/,/^  }/p' "$qml" | sed -n '2p' | tr -d '[:space:]')
    if [ "$first" != return ]; then
      echo "PasswordlessSudo.qml refresh() still polls: first statement is '$first', not 'return' (#1385)" >&2
      exit 1
    fi
  fi

  manifest=$shell/widgets/Indicators.manifest.json
  if [ -e "$manifest" ] && grep -qF PasswordlessSudo "$manifest"; then
    echo "Indicators.manifest.json still offers PasswordlessSudo (#1385)" >&2
    exit 1
  fi

  when=$(sed '/^\/\//d' ${menu} | jq -r '.["setup.security.passwordless-sudo"].when // ""')
  if [ "$when" != false ]; then
    echo "setup.security.passwordless-sudo has when='$when', not 'false': the menu row is shown (#1385)" >&2
    exit 1
  fi

  # 39d35ba moved the implementation to omarchy-security-passwordless-login and left
  # the old name as a hidden wrapper that execs it; both are entry points (#2155).
  bin=${omarchy}/share/omarchy/bin
  upstream=${omarchy.src}/bin
  login=$bin/omarchy-security-passwordless-login
  [ -e "$upstream/omarchy-security-passwordless-login" ] || login=$bin/omarchy-setup-security-passwordless-login
  # Either name shipping means the feature ships; a vanished wrapper must not skip this.
  if [ -e "$upstream/omarchy-security-passwordless-login" ] || [ -e "$upstream/omarchy-setup-security-passwordless-login" ]; then
    test -x "$login"
    grep -qF 'BarIndicator { visible: false }' "$shell/indicators/PasswordlessLogin.qml"
    test -f "$manifest"
    test -f "$shell/widgets/Indicators.qml"
    if grep -qF PasswordlessLogin "$manifest" "$shell/widgets/Indicators.qml"; then
      echo "The bar still offers the Arch passwordless-login indicator" >&2
      exit 1
    fi
    sed '/^\/\//d' ${menu} | jq -e '.["setup.security.passwordless-login"].when == "false"' >/dev/null
    # Check the refusal before executing even the read-only status path.
    grep -qE '^# omarchy:summary=.+$' "$login"
    grep -qF 'Passwordless login is configured through your NixOS configuration.' "$login"
    if [ "$login" != "$bin/omarchy-setup-security-passwordless-login" ] && [ -e "$upstream/omarchy-setup-security-passwordless-login" ]; then
      grep -qFx '# omarchy:hidden=true' "$bin/omarchy-setup-security-passwordless-login"
    fi
    for entry in omarchy-security-passwordless-login omarchy-setup-security-passwordless-login; do
      [ -e "$upstream/$entry" ] || continue
      test -x "$bin/$entry"
      rc=0
      response=$(PATH=$bin:$PATH "$bin/$entry" --active 2>&1) || rc=$?
      test "$rc" -eq 1 && test -z "$response" || {
        echo "$entry --active is not a silent no (exit $rc): $response" >&2
        exit 1
      }
      rc=0
      response=$(PATH=$bin:$PATH "$bin/$entry" always 2>&1) || rc=$?
      test "$rc" -eq 1 && [[ $response == *'configured through your NixOS configuration'* ]] || {
        echo "$entry always did not refuse (exit $rc): $response" >&2
        exit 1
      }
    done
    # The sleep lock and lid close skip locking when this answers yes.
    for caller in omarchy-system-sleep-lock omarchy-system-lid-close; do
      # Comments cut first, trailing ones too: a call in a comment asks nothing.
      asked=$(sed 's/#.*//' "$bin/$caller" | grep -oE 'omarchy-(setup-)?security-passwordless-login --active' || true)
      test -n "$asked" || {
        echo "$caller no longer asks omarchy-security-passwordless-login --active in code" >&2
        exit 1
      }
      rc=0
      response=$(PATH=$bin:$PATH $asked 2>&1) || rc=$?
      test "$rc" -eq 1 && test -z "$response" || {
        echo "$caller asks '$asked', which does not answer a silent no (exit $rc)" >&2
        exit 1
      }
    done
  fi
  touch "$out"
''
