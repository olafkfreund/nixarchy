{ pkgs, omarchy }:
# #2349: the elsewhen panel shows the time.timeZone guidance instead of trying
# to set the zone. Node runs the BUILT Model.js (tests/AGENTS.md has the why)
# against stubs that log each call, so the check sees what would run.
pkgs.runCommand "nixarchy-elsewhen-timezone" { nativeBuildInputs = [ pkgs.nodejs ]; } ''
  mkdir stubs
  for c in sudo timedatectl omarchy-apply-timezone omarchy-notification-send omarchy-shell; do
    printf '#!${pkgs.runtimeShell}\n${pkgs.jq}/bin/jq -cn '"'"'$ARGS.positional'"'"' --args %s "$@" >> "$STUB_LOG"\n' "$c" > stubs/$c
    chmod +x stubs/$c
  done
  node ${./elsewhen-timezone.js} ${omarchy}/share/omarchy/shell/plugins/panels/elsewhen/Model.js "$PWD/stubs" "$PWD/calls.log"
  touch $out
''
