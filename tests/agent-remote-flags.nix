{ pkgs, reference }:
# The packaged Codex still knows the options agent-remote starts it with (#2467).
# Codex calls them experimental, so a bump can rename them. The unit's own start
# script runs, with --help behind its options. Claude Code is unfree: not here.
let
  c =
    (reference.extendModules {
      modules = [ { programs.nixarchy.services.agent-remote.codex.enable = true; } ];
    }).config;
  start = c.systemd.services.nixarchy-agent-codex.serviceConfig.ExecStart;
in
pkgs.runCommand "nixarchy-agent-remote-flags" { } ''
  export HOME=$TMPDIR
  if ! ${start} --help > out 2>&1; then
    echo "Codex refuses the options agent-remote uses:"; cat out; exit 1
  fi
  if ${start} --not-an-option --help > out 2>&1; then
    echo "Codex accepts any option before --help, so this check proves nothing"; exit 1
  fi
  grep -F -- --not-an-option out || { echo "refused, but for another reason:"; cat out; exit 1; }
  touch $out
''
