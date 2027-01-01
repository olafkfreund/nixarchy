# Moves an MCP server nixarchy wrote into Codex's config.toml to its current
# store path (#2514). appendToml adds a table once and then leaves it alone, so
# the path it wrote goes stale, and a garbage collection breaks the server.
#
# Only a command that is a store path to one of the named programs is ours.
# Anything else in the file is the user's and stays byte for byte.
{
  writeShellApplication,
  coreutils,
  diffutils,
  gawk,
}:
writeShellApplication {
  name = "nixarchy-codex-mcp-refresh";
  runtimeInputs = [
    coreutils
    diffutils
    gawk
  ];
  text = ''
    # Usage: nixarchy-codex-mcp-refresh <config.toml> <table> <fragment.toml> <program>...
    conf=$1 table=$2 fragment=$3
    shift 3
    programs=$(IFS='|'; echo "$*")

    new=$(awk -F'"' '/^command *= *"/ { print $2; exit }' "$fragment")
    [ -n "$new" ] || {
      echo "nixarchy: $fragment names no command; leaving $conf alone" >&2
      exit 0
    }
    [ -r "$conf" ] && [ -w "$conf" ] || {
      echo "nixarchy: $conf is read-only; leaving [$table] alone" >&2
      exit 0
    }

    # Beside the file, so the mv is an atomic rename.
    read=$(mktemp "$conf.XXXXXX")
    edited=$(mktemp "$conf.XXXXXX")
    trap 'rm -f "$read" "$edited"' EXIT
    cat "$conf" >"$read"

    # Only the path changes, so the line keeps its spacing and its ending.
    awk -v header="[$table]" -v new="\"$new\"" \
      -v ours="^[ \t]*command[ \t]*=[ \t]*\"/nix/store/[a-z0-9]{32}-[^/\"]+/bin/($programs)\"[ \t\r]*$" '
      /^[ \t]*\[/ { h = $0; sub(/#.*/, "", h); gsub(/[ \t\r]/, "", h); inside = (h == header) }
      inside && $0 ~ ours { sub(/"[^"]*"/, new) }
      { printf "%s%s", $0, RT }
    ' "$read" >"$edited"

    cmp -s "$read" "$edited" && exit 0
    # Codex writes this file too: a save since it was read above wins.
    cmp -s "$read" "$conf" || {
      echo "nixarchy: $conf changed meanwhile; [$table] is moved at the next activation" >&2
      exit 0
    }
    chmod --reference="$conf" "$edited"
    mv "$edited" "$conf"
    echo "nixarchy: [$table] in $conf now names the current store path"
  '';
}
