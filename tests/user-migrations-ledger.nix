{
  pkgs,
  omarchySrc,
  ledgerFile ? ../data/user-migrations.nix,
  commandsFile ? ../data/user-migration-commands.nix,
  # The fixture run (checks.user-migrations-ledger-propose, #2299): pass only when
  # the check fails, prints both proposals, and each pasted proposal still fails.
  expectFail ? false,
}:
# Every Omarchy migration that touches a user's files has a decision in
# data/user-migrations.nix, or is listed there as predating v4.0.6 (#1610),
# including migrations calling a `follow = true` command in data/user-migration-commands.nix (#1763).
# Why: docs/internals/pkgs/patching.md#user-file-migrations-1610
let
  # is-quattro.nix, true for edge's `edge-` pins and main's 4.6.x tag alike; rows may be marked edge = "only" or "absent".
  isEdge =
    if import ../pkgs/omarchy/is-quattro.nix pkgs.lib pkgs.omarchy.version then "true" else "false";
  ledger = pkgs.writeText "user-migrations.json" (builtins.toJSON (import ledgerFile));
  commandsLedger = pkgs.writeText "user-migration-commands.json" (
    builtins.toJSON (import commandsFile)
  );
  proposeRun = ''
    export NIX_STORE_DIR=$PWD/nix-store NIX_STATE_DIR=$PWD/nix-state NIX_LOG_DIR=$PWD/nix-log
    fail() {
      echo "user-migrations-ledger-propose: $*" >&2
      exit 1
    }
    want() { # file text
      grep -qF -- "$2" "$1" || fail "no '$2' in $1: $(cat "$1")"
    }
    if check >out1 2>err1; then fail "the check passed with a migration and a command missing"; fi
    want err1 "migrations that touch user files with no row in data/user-migrations.nix:"
    want err1 "commands a migration runs with no row in data/user-migration-commands.nix:"
    want out1 "Proposed rows (every decision is FIXME: read the migration, decide, then paste):"
    want out1 '  "1000000002" = {'
    want out1 '    decision = "FIXME"; # ported | partial | not-needed | declined'
    want out1 '    # runs: omarchy-known (data/user-migration-commands.nix: follow = true)'
    want out1 '    # like 1000000001 (also runs omarchy-known): ported/upstream -- fixture: refresh the theme'
    want out1 '  "omarchy-unknown" = {'
    want out1 '    follow = "FIXME";'
    want out1 '    # touches: line 2: rm -f ~/.config/fixture/panel.json'
    want out1 '    # called by 1000000003 line 2: omarchy-unknown --reset'
    # paste <id> <ledger.nix> <out.json>: the proposal is valid Nix and lands in the file.
    paste() {
      sed -n "/^  \"$1\" = {\$/,/^  };\$/p" out1 >row
      [ -s row ] || fail "no proposal block for $1"
      { head -n -1 "$2"; cat row; echo '}'; } >pasted.nix
      nix-instantiate --eval --strict --json "$PWD/pasted.nix" >"$3" || fail "the pasted $1 row is not valid Nix"
    }
    paste 1000000002 ${ledgerFile} ledger2.json
    if ledger_json=$PWD/ledger2.json check >/dev/null 2>err2; then fail "a pasted FIXME migration row passed"; fi
    want err2 "rows whose decision is not ported, partial, not-needed or declined:"
    want err2 "1000000002: FIXME"
    ! grep -qF "migrations that touch user files with no row" err2 || fail "the pasted migration row was not read"
    paste omarchy-unknown ${commandsFile} commands2.json
    if commands_json=$PWD/commands2.json check >/dev/null 2>err3; then fail "a pasted FIXME command row passed"; fi
    want err3 "omarchy-unknown: follow must be boolean and reason non-empty"
    ! grep -qF "commands a migration runs with no row" err3 || fail "the pasted command row was not read"
    echo "user-migrations-ledger-propose: both proposals printed, and each fails once pasted"
  '';
in
pkgs.runCommand "nixarchy-user-migrations-ledger"
  {
    nativeBuildInputs = [
      pkgs.jq
      pkgs.gnugrep
    ]
    ++ pkgs.lib.optional expectFail pkgs.nix;
  }
  ''
    set -euo pipefail
    ledger_json=${ledger}
    commands_json=${commandsLedger}
    check() (
    hits=$(grep -lE 'HOME|XDG_CONFIG|\.config|shell\.json|~/' ${omarchySrc}/migrations/*.sh) || {
      echo "no migration in ${omarchySrc}/migrations matched the triage grep" >&2
      exit 1
    }
    # An empty list is not "all decided" (AGENTS.md §4).
    [ -n "$hits" ] || { echo "the triage grep found nothing" >&2; exit 1; }
    for f in $hits; do
      f=''${f##*/}
      printf '%s\n' "''${f%.sh}"
    done | sort >triage
    : >truncated-commands
    for bin in ${omarchySrc}/bin/omarchy-*; do
      [ -f "$bin" ] || continue
      command=''${bin##*/}
      case "$command" in
        *[!a-z0-9-]*) printf '  %s\n' "$command" >>truncated-commands ;;
      esac
    done
    if [ -s truncated-commands ]; then
      echo "omarchy-* commands whose names the scan would truncate:" >&2
      cat truncated-commands >&2
      exit 1
    fi
    : >command-callers
    for f in ${omarchySrc}/migrations/*.sh; do
      id=''${f##*/}
      id=''${id%.sh}
      if grep -qxF "$id" triage; then continue; fi
      words=$(grep -oE 'omarchy-[a-z0-9-]+' "$f") || {
        [ "$?" = 1 ] || exit 1
        continue
      }
      for command in $words; do
        bin=${omarchySrc}/bin/$command
        if [ -f "$bin" ] && grep -qE 'HOME|XDG_CONFIG|\.config|shell\.json|~/' "$bin"; then
          printf '%s\t%s\n' "$command" "$id" >>command-callers
        fi
      done
    done
    cut -f1 command-callers | sort -u >needed-commands
    [ ! -s command-callers ] || [ -s needed-commands ] || {
      echo "the command scan found callers but no commands" >&2
      exit 1
    }
    # #2299: a "no row" finding also prints a proposal on stdout. Every proposal
    # is FIXME, which this check rejects, so a pasted row fails until decided.
    header_done=
    propose_header() {
      [ -z "$header_done" ] || return 0
      header_done=1
      printf '%s\n' 'Proposed rows (every decision is FIXME: read the migration, decide, then paste):'
    }
    touches() { # file
      grep -nE 'HOME|XDG_CONFIG|\.config|shell\.json|~/' "$1" | head -5 | cut -c1-100 \
        | sed 's/^\([0-9]*\):/    # touches: line \1: /' || true
    }
    propose_migration() { # id
      local id=$1 f=${omarchySrc}/migrations/$1.sh cmds c follow like=0 g other row
      propose_header
      printf '  "%s" = {\n' "$id"
      printf '    decision = "FIXME"; # ported | partial | not-needed | declined\n'
      printf '    reason = "FIXME";\n'
      touches "$f"
      cmds=$(grep -oE 'omarchy-[a-z0-9-]+' "$f" | sort -u) || cmds=
      for c in $cmds; do
        follow=$(jq -r --arg c "$c" '.[$c] | select(. != null) | .follow' active-commands) || return 1
        [ -n "$follow" ] || continue
        printf '    # runs: %s (data/user-migration-commands.nix: follow = %s)\n' "$c" "$follow"
        [ "$like" -lt 2 ] || continue
        for g in ${omarchySrc}/migrations/*.sh; do
          other=''${g##*/}
          other=''${other%.sh}
          [ "$other" != "$id" ] || continue
          grep -qE "(^|[^a-z0-9-])$c([^a-z0-9-]|\$)" "$g" || continue
          row=$(jq -r --arg k "$other" '.[$k] // empty | "\(.decision)/\(.run // "-") -- \(.reason)"' active-ledger) || return 1
          [ -n "$row" ] || continue
          printf '    # like %s (also runs %s): %s\n' "$other" "$c" "$(printf '%s' "$row" | cut -c1-120)"
          like=$((like + 1))
          break
        done
      done
      printf "    # pin: on an edge carry, add edge = \"only\" if main's tag has no migrations/%s.sh\n" "$id"
      printf '  };\n'
    }
    propose_command() { # command
      local c=$1 callers id
      propose_header
      printf '  "%s" = {\n' "$c"
      printf '    follow = "FIXME"; # true when what it writes counts for the migrations that run it\n'
      printf '    reason = "FIXME";\n'
      touches ${omarchySrc}/bin/$c
      callers=$(awk -F '\t' -v c="$c" '$1 == c { print $2 }' command-callers | sort -u | head -3) || callers=
      for id in $callers; do
        grep -nF "$c" ${omarchySrc}/migrations/$id.sh | head -1 | cut -c1-100 \
          | sed "s/^\([0-9]*\):/    # called by $id line \1: /" || true
      done
      printf '  };\n'
    }
    ids=$(jq -r '(del(.predates) | keys[]), .predates[]' "$ledger_json") || exit 1
    printf '%s\n' "$ids" | sort >ledger
    status=0
    # Every row is validated under both pins; only then are inactive ones dropped.
    bad_edge=$(jq -r 'del(.predates) | to_entries[]
      | select(.value | has("edge")) | select(.value.edge | IN("only", "absent") | not)
      | "\(.key): edge=\(.value.edge)"' "$ledger_json") || exit 1
    if [ -n "$bad_edge" ]; then
      echo "rows whose edge marker is not only or absent:" >&2
      printf '  %s\n' "$bad_edge" >&2
      status=1
    fi
    jq --argjson edge ${isEdge} 'del(.predates) | with_entries(
      select((.value.edge // "") as $e | ($e == "only" and ($edge | not) or $e == "absent" and $edge) | not))' "$ledger_json" >active-ledger
    active=$(jq -r 'keys[]' active-ledger && jq -r '.predates[]' "$ledger_json") || exit 1
    printf '%s\n' "$active" | sort >active
    old_via=$(jq -r 'del(.predates) | to_entries[] | select(.value | has("via")) | .key' "$ledger_json") || exit 1
    if [ -n "$old_via" ]; then
      echo "rows with an obsolete via field:" >&2
      printf '  %s\n' $old_via >&2
      status=1
    fi
    bad_command_edge=$(jq -r 'to_entries[]
      | select(.value | has("edge")) | select(.value.edge | IN("only", "absent") | not)
      | "\(.key): edge=\(.value.edge)"' "$commands_json") || exit 1
    if [ -n "$bad_command_edge" ]; then
      echo "command rows whose edge marker is not only or absent:" >&2
      printf '  %s\n' "$bad_command_edge" >&2
      status=1
    fi
    bad_command=$(jq -r 'to_entries[]
      | select((.value.follow | type) != "boolean" or (.value.reason | type) != "string" or .value.reason == "")
      | "\(.key): follow must be boolean and reason non-empty"' "$commands_json") || exit 1
    if [ -n "$bad_command" ]; then
      echo "malformed rows in data/user-migration-commands.nix:" >&2
      printf '  %s\n' "$bad_command" >&2
      status=1
    fi
    jq --argjson edge ${isEdge} 'with_entries(
      select((.value.edge // "") as $e | ($e == "only" and ($edge | not) or $e == "absent" and $edge) | not))' "$commands_json" >active-commands
    jq -r 'keys[]' active-commands >active-command-names
    missing_commands=$(comm -23 needed-commands active-command-names)
    # #1896: an edge-only row an older edge pin (a fallback build) may not need yet is reported, not fatal.
    jq -r 'to_entries[] | select(.value.edge == "only") | .key' active-commands | sort >edge-only-commands
    comm -13 needed-commands active-command-names >extra-commands
    pending_commands=$(comm -12 extra-commands edge-only-commands)
    extra_commands=$(comm -23 extra-commands edge-only-commands)
    if [ -n "$pending_commands" ]; then
      echo "edge-only command rows this pin does not have yet:" $pending_commands
    fi
    if [ -n "$missing_commands" ]; then
      echo "commands a migration runs with no row in data/user-migration-commands.nix:" >&2
      printf '  %s\n' $missing_commands >&2
      for c in $missing_commands; do propose_command "$c" || exit 1; done
      status=1
    fi
    if [ -n "$extra_commands" ]; then
      echo "rows in data/user-migration-commands.nix that the pinned source does not need:" >&2
      printf '  %s\n' $extra_commands >&2
      status=1
    fi
    while IFS=$'\t' read -r command id; do
      [ -n "$command" ] || continue
      if [ "$(jq -r --arg command "$command" '.[$command].follow' active-commands)" = true ]; then
        printf '%s\n' "$id" >>triage
      fi
    done <command-callers
    sort -u triage -o triage
    missing=$(comm -23 triage active)
    jq -r 'to_entries[] | select(.value.edge == "only") | .key' active-ledger | sort >edge-only-rows
    comm -13 triage active >extra-rows
    pending=$(comm -12 extra-rows edge-only-rows)
    extra=$(comm -23 extra-rows edge-only-rows)
    if [ -n "$pending" ]; then
      echo "edge-only rows this pin does not have yet:" $pending
    fi
    if [ -n "$missing" ]; then
      echo "migrations that touch user files with no row in data/user-migrations.nix:" >&2
      printf '  %s\n' $missing >&2
      for id in $missing; do propose_migration "$id" || exit 1; done
      status=1
    fi
    if [ -n "$extra" ]; then
      echo "rows in data/user-migrations.nix that the pinned source does not need:" >&2
      printf '  %s\n' $extra >&2
      status=1
    fi
    dupes=$(sort ledger | uniq -d)
    if [ -n "$dupes" ]; then
      echo "ids both decided and listed in predates:" >&2
      printf '  %s\n' $dupes >&2
      status=1
    fi
    bad=$(jq -r 'del(.predates) | to_entries[]
      | select(.value.decision | IN("ported", "partial", "not-needed", "declined") | not)
      | "\(.key): \(.value.decision)"' "$ledger_json") || exit 1
    if [ -n "$bad" ]; then
      echo "rows whose decision is not ported, partial, not-needed or declined:" >&2
      printf '  %s\n' "$bad" >&2
      status=1
    fi
    bad_run=$(jq -r 'del(.predates) | to_entries[]
      | select((.value.decision | IN("ported", "partial")) and (.value.run | IN("bar", "upstream", "edited", "port") | not)
          or ((.value.decision | IN("ported", "partial") | not) and (.value | has("run"))))
      | "\(.key): decision=\(.value.decision), run=\(.value.run // "missing")"' "$ledger_json") || exit 1
    if [ -n "$bad_run" ]; then
      echo "rows with a missing, invalid or misplaced run:" >&2
      printf '  %s\n' "$bad_run" >&2
      status=1
    fi
    [ "$status" = 0 ] || exit 1
    echo "$(wc -l <triage) user-file migrations, every one decided"
    )
    ${if expectFail then proposeRun else "check"}
    touch $out
  ''
