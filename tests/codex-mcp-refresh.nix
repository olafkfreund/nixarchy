# pkgs/codex-mcp-refresh.nix moves our MCP servers in Codex's config.toml to
# their current store path, and touches nothing else in the file (#2514).
{ pkgs }:
let
  refresh = pkgs.callPackage ../pkgs/codex-mcp-refresh.nix { };
  old = "/nix/store/00000000000000000000000000000000-mcp-nixos-3.0.1/bin/mcp-nixos";
  older = "/nix/store/11111111111111111111111111111111-mcp-nixarchy-5.0.0/bin/mcp-nixarchy";
  new = "/nix/store/22222222222222222222222222222222-mcp-nixarchy-5.1.1/bin/mcp-nixarchy";
  fragment = pkgs.writeText "fragment.toml" ''
    [mcp_servers.nixos]
    command = "${new}"
  '';
  # Our table between the user's own, with keys and comments they added, and the
  # same store path in a table that is not ours to change.
  config =
    command:
    pkgs.writeText "config.toml" ''
      # my settings
      model = "gpt"

      [mcp_servers.mine]
      command = "${old}"

      [mcp_servers.nixos]
      # slow machine
      command = ${command}
      startup_timeout_sec = 60
      enabled = false

      [mcp_servers.nixos.env]
      command = "${old}"

      [tui]
      theme = "dark"	# tab before this
    '';
  run = "${refresh}/bin/nixarchy-codex-mcp-refresh config.toml mcp_servers.nixos ${fragment} mcp-nixarchy mcp-nixos";
in
pkgs.runCommand "nixarchy-codex-mcp-refresh" { } ''
  start() { rm -f config.toml; cp "$1" config.toml; chmod 600 config.toml; }
  same() { cmp config.toml "$1" || { echo "$2" >&2; diff "$1" config.toml >&2; exit 1; }; }

  # Ours, under the old name and the current one: only that one line changes.
  for stale in ${config ''"${old}"''} ${config ''"${older}"''}; do
    start "$stale"
    ${run}
    same ${config ''"${new}"''} "a stale store path of ours was not replaced cleanly"
    [ "$(stat -c %a config.toml)" = 600 ] || { echo "the file's mode changed" >&2; exit 1; }
    inode=$(stat -c %i config.toml)
    ${run}
    [ "$(stat -c %i config.toml)" = "$inode" ] || { echo "a second run rewrote the file" >&2; exit 1; }
  done

  # The user's: a command by name, another program in the store, a path of their
  # own to our program, and a command line they added to.
  for theirs in ${config ''"mcp-nixarchy"''} \
    ${config ''"/nix/store/33333333333333333333333333333333-wrapper/bin/my-nixos"''} \
    ${config ''"/home/me/bin/mcp-nixarchy"''} \
    ${config ''"${old}" # pinned by me''}; do
    start "$theirs"
    ${run}
    same "$theirs" "a command the user wrote was changed"
  done

  # Ours in another layout: only the path changes.
  layout() { printf '[ mcp_servers.nixos ] # mine\r\n\tcommand="%s" \r\nx = 1' "$1" >"$2"; }
  layout "${old}" stale.toml
  layout "${new}" fresh.toml
  start stale.toml
  ${run}
  same fresh.toml "a stale path in another layout was not replaced cleanly"

  # A read-only file is left alone, and is not an error.
  start stale.toml
  chmod 400 config.toml
  ${run}
  same stale.toml "a read-only file was changed"

  # A save between our read and our write wins. The cat that reads the file is
  # the last moment before the edit, so this one saves right after it.
  mkdir bin
  { echo '#!${pkgs.runtimeShell}'; echo '${pkgs.coreutils}/bin/cat "$@"; echo "saved = true" >>config.toml'; } >bin/cat
  chmod +x bin/cat
  start stale.toml
  sed "s#^export PATH=\"#&$PWD/bin:#" ${refresh}/bin/nixarchy-codex-mcp-refresh >racing
  grep -q "$PWD/bin:" racing
  bash racing config.toml mcp_servers.nixos ${fragment} mcp-nixarchy mcp-nixos
  grep -q "saved = true" config.toml || { echo "a save made meanwhile was lost" >&2; exit 1; }

  # A last line without a newline stays without one.
  printf '[mcp_servers.nixos]\ncommand = "mcp-nixarchy"\n[tui]\ntheme = "dark"' >nonl.toml
  start nonl.toml
  ${run}
  same nonl.toml "a file without a final newline was changed"

  [ "$(ls | grep -c "^config.toml")" = 1 ] || { echo "a temporary file was left behind" >&2; exit 1; }
  echo "codex-mcp-refresh: ours follows the store path, the user's file stays as it was"
  touch $out
''
