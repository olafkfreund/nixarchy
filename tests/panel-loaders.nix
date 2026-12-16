{
  pkgs,
  omarchy,
  omarchySrc,
}:
# #1155: an Instantiator handed a fresh JS array as its model cannot diff it,
# so ANY plugin change rebuilt every panel, not just the changed one.
# Upstream's own measurement (#13439): two OSDs running at once in 1 of 5
# busy-session runs, each registering its own IpcHandler. p620's own
# duplicate-handler counts are a separate matter -- bar widgets, one per
# monitor -- and are not evidence for this bug; see docs/internals/pkgs/patching.md's #1155
# section. Carries omacom/omarchy@0066ea216b (#13439): the panel list lives
# in a ListModel synced in place, so an entry whose plugin still loads the
# same way keeps its Loader.
#
# This runs tests/panel-loaders.py against BUILT shell.qml, and carries its
# own negative control (AGENTS.md section 4, after
# tests/shell-restart-race.nix's pattern): the same script run against
# upstream's unpatched shell.qml MUST fail. If it no longer does, this check
# can no longer tell the bug from the fix.
pkgs.runCommand "nixarchy-panel-loaders"
  {
    nativeBuildInputs = [ pkgs.python3 ];
  }
  ''
    script=${./panel-loaders.py}
    upstream=${omarchySrc}/shell/shell.qml
    patched=${omarchy}/share/omarchy/shell/shell.qml
    [ -f "$upstream" ] && [ -f "$patched" ] || { echo "shell.qml missing ($upstream, $patched)" >&2; exit 1; }

    # The negative control. Upstream's own shell.qml was the control until
    # quattro adopted the fix (#1278 edge), so the bug is now reintroduced
    # into a copy of what ships: the Instantiator handed a plain array again.
    # The detector must fail on that, or it can no longer tell bug from fix.
    sed 's/model: panelEntryModel/model: panelEntries/' "$patched" > broken.qml
    ! cmp -s "$patched" broken.qml || { echo "FAIL: the control's break did not land" >&2; exit 1; }
    if python3 "$script" broken.qml > control.log 2>&1; then
      echo "FAIL: the control passed with the bug reintroduced --" \
        "this check can no longer tell the bug from the fix"
      cat control.log
      exit 1
    fi
    # Failing is not enough: it must fail on the bug, not on a crash.
    grep -q 'FAIL: Instantiator' control.log || {
      echo "FAIL: the control failed, but not on the panel Instantiator:"
      cat control.log
      exit 1
    }
    echo "control: the reintroduced bug fails, as it should:"
    cat control.log
    # Upstream itself is read only for the record.
    python3 "$script" "$upstream" > upstream.log 2>&1 || true
    echo "upstream's own shell.qml, for the record:"
    cat upstream.log

    # The real check: what ships.
    if ! python3 "$script" "$patched" > built.log 2>&1; then
      echo "FAIL: the built shell.qml does not keep panel loaders across a plugin change:"
      cat built.log
      exit 1
    fi
    cat built.log
    touch $out
  ''
