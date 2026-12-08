{ pkgs, omarchySrc }:
let
  inherit (pkgs) lib;
  # The curated list as modules/apps.nix builds it: appAttrTable's keys are what
  # nixarchy-pkg-add refuses, and templateRow's `#@ id` markers are the catalogue.
  available = lib.filterAttrs (_: a: !(a ? unavailable)) (import ../data/apps.nix);
  curatedKeys = pkgs.writeText "curated-keys" (
    lib.concatMapStrings (k: "${k}\n") (
      lib.unique (
        lib.concatLists (lib.mapAttrsToList (n: a: [ n ] ++ lib.optional (a ? attr) a.attr) available)
      )
    )
  );
  templates = pkgs.writeTextDir "apps-template.nix" (
    lib.concatMapStrings (n: "    # ${n}.enable = true;  #@ ${n}\n") (lib.attrNames available)
  );
in
pkgs.runCommand "nixarchy-default-agent-routes" { } ''
  set -euo pipefail
  script=${../pkgs/omarchy/nix-bin/omarchy-default-agent}
  menu=${omarchySrc}/default/omarchy/omarchy-menu.jsonc
  tools=${pkgs.coreutils}/bin:${pkgs.bash}/bin:${pkgs.gnugrep}/bin
  grep_bin=${pkgs.gnugrep}/bin/grep
  sed_bin=${pkgs.gnused}/bin/sed
  real_home=$HOME
  log=$TMPDIR/log
  out_file=$TMPDIR/output
  failures=$TMPDIR/failures
  : > "$failures"
  export log agent_file WANT PKG_ADD_RC
  PKG_ADD_RC=0

  fail() { printf 'default-agent-routes: %s\n' "$*" >> "$failures"; }
  has() { "$grep_bin" -Fq -- "$2" "$1" || fail "$3: missing $2"; }
  lacks() { if "$grep_bin" -Fq -- "$2" "$1"; then fail "$3: unexpectedly found $2"; fi; }
  lacks_line() { if "$grep_bin" -Fxq -- "$2" "$1"; then fail "$3: unexpectedly found $2"; fi; }
  empty() { [ ! -s "$1" ] || fail "$2: unexpected call $(head -n 1 "$1")"; }

  mkdir -p "$TMPDIR/stubs" "$TMPDIR/mise-bin"
  # Refuses a curated app with exit 1, as the real one does (#2165).
  printf '%s\n' '#!${pkgs.bash}/bin/bash' 'printf "pkg-add %s\n" "$*" >> "$log"' \
    'if ${pkgs.gnugrep}/bin/grep -Fxq -- "$1" ${curatedKeys}; then echo "$1 curated: nixarchy-app-enable" >&2; exit 1; fi' \
    'exit "$PKG_ADD_RC"' > "$TMPDIR/stubs/nixarchy-pkg-add"
  printf '%s\n' '#!${pkgs.bash}/bin/bash' 'printf "app-enable %s\n" "$*" >> "$log"' > "$TMPDIR/stubs/nixarchy-app-enable"
  export NIXARCHY_TEMPLATES=${templates}
  printf '%s\n' '#!${pkgs.bash}/bin/bash' 'printf "apply %s\n" "$(cat "$agent_file")" >> "$log"' > "$TMPDIR/stubs/nixarchy-apply"
  printf '%s\n' '#!${pkgs.bash}/bin/bash' 'printf "launched %s\n" "$(command -v "$WANT")" >> "$log"' 'exit 0' > "$TMPDIR/stubs/omarchy-agent"
  printf '%s\n' '#!${pkgs.bash}/bin/bash' 'printf "launcher %s\n" "$*" >> "$log"' > "$TMPDIR/stubs/omarchy-launch-floating-terminal-with-presentation"
  printf '%s\n' '#!${pkgs.bash}/bin/bash' 'printf "harness-entry %s\n" "$*" >> "$log"' > "$TMPDIR/stubs/omarchy-agent-launcher"
  printf '%s\n' '#!${pkgs.bash}/bin/bash' 'echo mise >> "$log"' > "$TMPDIR/mise-bin/mise"
  chmod +x "$TMPDIR"/stubs/* "$TMPDIR/mise-bin/mise"
  # The package patches this shebang at install. A sandbox has no /usr/bin/env.
  { printf '#!%s\n' ${pkgs.bash}/bin/bash; tail -n +2 ${../pkgs/omarchy/nix-bin/omarchy-agent-real-path}; } > "$TMPDIR/stubs/omarchy-agent-real-path"
  chmod +x "$TMPDIR/stubs/omarchy-agent-real-path"

  make_agent() {
    mkdir -p "$1"
    printf '%s\n' '#!${pkgs.bash}/bin/bash' 'exit 0' > "$1/$2"
    chmod +x "$1/$2"
  }

  run_case() {
    local id=$1 mode=$2 dirs=$3 source_script=$script prior=-
    [ "$#" -lt 4 ] || source_script=$4
    [ "$#" -lt 5 ] || prior=$5
    export HOME=$TMPDIR/home XDG_DATA_HOME=$TMPDIR/home/data
    export XDG_STATE_HOME=$TMPDIR/home/state XDG_CONFIG_HOME=$TMPDIR/home/config
    export XDG_CACHE_HOME=$TMPDIR/home/cache WANT=$id
    agent_file=$HOME/.config/omarchy/defaults/agent
    rm -rf "$HOME"
    mkdir -p "$HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME"
    if [ "$prior" != - ]; then
      mkdir -p "$(dirname "$agent_file")"
      printf '%s\n' "$prior" > "$agent_file"
    fi
    : > "$log"
    export PATH=$dirs:$TMPDIR/stubs:$tools
    rc=0
    if [ "$mode" = plain ]; then
      ${pkgs.bash}/bin/bash "$source_script" "$id" > "$out_file" 2>&1 </dev/null || rc=$?
    elif [ "$mode" = select ]; then
      # Unquoted: "local <model>" is two arguments.
      ${pkgs.bash}/bin/bash "$source_script" --select $id > "$out_file" 2>&1 </dev/null || rc=$?
    elif [ "$mode" = installed ]; then
      ${pkgs.bash}/bin/bash "$source_script" --installed "$id" > "$out_file" 2>&1 </dev/null || rc=$?
    else
      ${pkgs.bash}/bin/bash "$source_script" --install "$id" > "$out_file" 2>&1 </dev/null || rc=$?
    fi
  }

  harness=0 legacy=0
  "$grep_bin" -Eq '"agent\.harness\.[a-z0-9-]+"' "$menu" && harness=1
  "$grep_bin" -Eq '"setup\.default\.agent\.[a-z0-9-]+"' "$menu" && legacy=1
  if [ "$harness" -eq 0 ] && [ "$legacy" -eq 0 ] && ! "$grep_bin" -q '"agent\.' "$menu"; then
    # Quattro dropped the Agent menu (upstream #19785); its ids are the
    # canonical agent="..." of upstream's own script, local included.
    row_text=$("$grep_bin" -oE '(^|[ ;])agent="[a-z0-9-]+"' ${omarchySrc}/bin/omarchy-default-agent |
      "$sed_bin" 's/.*agent="//;s/"$//' | sort -u) || fail "cannot read upstream's agent ids"
    expect=25
    [ ! -f ${omarchySrc}/bin/omarchy-install-ai-cli ] || expect=23
  else
    [ "$harness" -ne "$legacy" ] || fail "menu must have exactly one of agent.harness or setup.default.agent rows (found harness=$harness legacy=$legacy)"
    prefix='setup\.default\.agent'
    [ "$harness" -eq 0 ] || prefix='agent\.harness'
    row_text=$("$grep_bin" -oE "\"$prefix\.[a-z0-9-]+\"" "$menu" |
      "$sed_bin" "s/^\"$prefix\.//;s/\"$//" | sort -u) || fail "cannot read menu rows"
    expect=24
  fi
  mapfile -t rows <<< "$row_text"
  [ "''${#rows[@]}" -ge 20 ] || fail "menu yielded fewer than 20 agent rows"
  [ "''${#rows[@]}" -eq "$expect" ] || fail "expected $expect agent ids, got ''${#rows[@]}"

  # Account-add must still see a recorded choice when its command is absent.
  if [ -n "''${rows[0]:-}" ]; then
    prior=''${rows[0]}
    export HOME=$TMPDIR/home XDG_DATA_HOME=$TMPDIR/home/data
    export XDG_STATE_HOME=$TMPDIR/home/state XDG_CONFIG_HOME=$TMPDIR/home/config
    export XDG_CACHE_HOME=$TMPDIR/home/cache
    agent_file=$HOME/.config/omarchy/defaults/agent
    rm -rf "$HOME"
    mkdir -p "$(dirname "$agent_file")" "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$XDG_CACHE_HOME"
    printf '%s\n' "$prior" > "$agent_file"
    export PATH=$TMPDIR/stubs:$tools
    rc=0
    ${pkgs.bash}/bin/bash "$script" > "$out_file" 2>&1 </dev/null || rc=$?
    [ "$rc" -eq 0 ] || fail "$prior recorded getter: exited $rc"
    [ "$(cat "$out_file")" = "$prior" ] || fail "$prior recorded getter: printed $(cat "$out_file")"
  fi

  for id in "''${rows[@]}"; do
    if PATH=$tools type -P "$id" >/dev/null 2>&1; then fail "$id: present on fixture PATH"; fi
  done

  for id in "''${rows[@]}"; do
    run_case "$id" --install "$TMPDIR/mise-bin"
    if [ "$rc" -eq 0 ]; then
      "$grep_bin" -Eq '^(pkg-add|app-enable) ' "$log" || fail "$id route: neither pkg-add nor app-enable"
      has "$log" 'apply ' "$id route"
    elif [ "$rc" -eq 1 ]; then
      has "$out_file" 'nixarchy does not install it' "$id route"
      empty "$log" "$id decline"
    else
      fail "$id route: exited $rc"
    fi
    lacks "$out_file" 'No way to install' "$id route"
    lacks_line "$log" 'mise' "$id route"
  done

  for pair in pi:pi-coding-agent omp:omp kilo:kilo cursor-agent:cursor-cli muse:muse-code; do
    IFS=: read -r id attr <<< "$pair"
    run_case "$id" --install "$TMPDIR/mise-bin"
    [ "$rc" -eq 0 ] || fail "$id attr: exited $rc"
    # Whole line: "pkg-add kilo" is a prefix of the retired kilocode-cli.
    "$grep_bin" -Fxq -- "pkg-add $attr" "$log" || fail "$id attr: missing pkg-add $attr"
    has "$log" "apply $id" "$id attr"
  done

  # Curated apps go through their app row, never pkg-add (#2165).
  for pair in claude:claude-code codex:codex opencode:opencode openclaw:openclaw amp:amp-cli; do
    IFS=: read -r id attr <<< "$pair"
    run_case "$id" --install "$TMPDIR/mise-bin"
    [ "$rc" -eq 0 ] || fail "$id curated: exited $rc"
    "$grep_bin" -Fxq -- "app-enable $attr" "$log" || fail "$id curated: missing app-enable $attr"
    lacks "$log" 'pkg-add' "$id curated"
    has "$log" "apply $id" "$id curated"
  done

  for pair in kimi:kimi-code mcode:minimax-code freebuff:freebuff commandcode:command-code ori:ori hermes:hermes-agent; do
    IFS=: read -r id attr <<< "$pair"
    for prior in claude -; do
      run_case "$id" --install "$TMPDIR/mise-bin" "$script" "$prior"
      [ "$rc" -eq 1 ] || fail "$id decline with $prior: exited $rc"
      has "$out_file" "$attr" "$id decline"
      empty "$log" "$id decline"
      if [ "$prior" = - ]; then
        [ ! -e "$agent_file" ] || fail "$id decline: created a default"
        has "$out_file" 'No default agent is set.' "$id decline"
      else
        [ "$(cat "$agent_file")" = claude ] || fail "$id decline: changed the default"
        has "$out_file" 'Your default agent is unchanged: claude.' "$id decline"
      fi
    done
  done
  run_case commandcode --install "$TMPDIR/mise-bin"
  has "$out_file" 'Command Code is unfree' 'commandcode note'
  for id in ori kimi; do
    run_case "$id" --install "$TMPDIR/mise-bin"
    lacks "$out_file" 'unfree' "$id note"
  done

  for id in "''${rows[@]}"; do
    for mode in --install plain; do
      run_case "$id" "$mode" "$TMPDIR/mise-bin"
      lacks_line "$log" 'mise' "$id $mode"
    done
  done
  "$sed_bin" -e '/^[[:space:]]*#/d' \
    -e '/^    \*\/mise\/shims | \*\/mise\/installs\/\* | \*\/mise\/command-wrappers\/\*) stale=true ;;$/d' \
    -e '/^if \[\[ \$stale == true \]\] && ! PATH=\$live_path command -v mise \&>\/dev\/null; then$/d' \
    "$script" > "$TMPDIR/no-mise-exceptions"
  if "$grep_bin" -Eq '(^|[^[:alnum:]_])mise([^[:alnum:]_]|$)' "$TMPDIR/no-mise-exceptions"; then
    fail "mise appears outside the two PATH-filter exceptions"
  fi

  "$sed_bin" '/pi | local) *echo pi-coding-agent/d' "$script" > "$TMPDIR/no-pi"
  ${pkgs.diffutils}/bin/cmp -s "$script" "$TMPDIR/no-pi" && fail "pi break did not land"
  run_case pi --install "$TMPDIR/mise-bin" "$TMPDIR/no-pi"
  [ "$rc" -eq 1 ] || fail "unknown route: exited $rc"
  has "$out_file" 'No way to install Pi is known.' 'unknown route'

  for dir in "$TMPDIR/old/mise/shims" "$TMPDIR/old/mise/installs/x/bin" "$TMPDIR/old/mise/command-wrappers/bin"; do
    make_agent "$dir" kimi
    make_agent "$dir" pi
    run_case kimi --install "$dir"
    [ "$rc" -eq 1 ] || fail "$dir: kimi shim was launched"
    has "$out_file" 'nixarchy does not install it' "$dir kimi"
    run_case pi --install "$dir"
    has "$log" 'pkg-add pi-coding-agent' "$dir pi"
  done

  make_agent "$TMPDIR/real/bin" kimi
  run_case kimi --install "$TMPDIR/old/mise/shims:$TMPDIR/real/bin"
  has "$log" "launched $TMPDIR/real/bin/kimi" 'real agent after shim'
  lacks "$log" 'pkg-add' 'real agent after shim'

  run_case kimi --install "$TMPDIR/old/mise/shims:$TMPDIR/real/bin:$TMPDIR/mise-bin"
  has "$log" "launched $TMPDIR/old/mise/shims/kimi" 'live mise outside shim'
  lacks_line "$log" 'mise' 'live mise outside shim'

  mkdir -p "$TMPDIR/old/mise/installs/mise/1/bin"
  cp "$TMPDIR/mise-bin/mise" "$TMPDIR/old/mise/installs/mise/1/bin/mise"
  run_case kimi --install "$TMPDIR/old/mise/shims:$TMPDIR/old/mise/installs/mise/1/bin"
  [ "$rc" -eq 1 ] || fail "mise inside installs vouched for a shim"
  has "$out_file" 'nixarchy does not install it' 'mise inside installs'

  for id in "''${rows[@]}"; do
    run_case "$id" plain "$TMPDIR/mise-bin"
    [ "$rc" -eq 0 ] || fail "$id terminal: exited $rc"
    has "$log" "launcher omarchy-default-agent --install $id" "$id terminal"
    lacks "$log" 'pkg-add' "$id terminal"
    lacks "$log" 'apply' "$id terminal"
    [ ! -e "$agent_file" ] || fail "$id terminal: recorded a default"
  done
  run_case kimi plain "$TMPDIR/real/bin"
  has "$log" "launched $TMPDIR/real/bin/kimi" 'present agent'
  # #1847: a selected harness gets quattro's launcher of its own, as upstream's selection does.
  "$grep_bin" -Fxq -- "harness-entry kimi" "$log" || fail "present agent: no omarchy-agent-launcher kimi"
  lacks "$log" 'launcher' 'present agent'
  [ "$(cat "$agent_file")" = kimi ] || fail "present agent was not recorded"

  # --installed answers by exit status and does nothing else (#1847).
  run_case kimi installed "$TMPDIR/real/bin"
  [ "$rc" -eq 0 ] || fail "--installed on a present agent: exited $rc"
  empty "$log" '--installed on a present agent'
  [ ! -e "$agent_file" ] || fail "--installed recorded a default"
  run_case pi installed "$TMPDIR/mise-bin"
  [ "$rc" -eq 1 ] || fail "--installed on an absent agent: exited $rc"
  empty "$log" '--installed on an absent agent'

  # --select makes an installed agent the default and opens nothing (upstream #19794).
  run_case kimi select "$TMPDIR/real/bin"
  [ "$rc" -eq 0 ] || fail "--select on a present agent: exited $rc"
  [ "$(cat "$agent_file")" = kimi ] || fail "--select did not record kimi"
  lacks "$log" 'launched' '--select on a present agent'
  lacks "$log" 'launcher omarchy-default-agent' '--select on a present agent'
  run_case kimi select "$TMPDIR/mise-bin" "$script" claude
  [ "$rc" -eq 1 ] || fail "--select on an absent agent: exited $rc"
  has "$out_file" 'is not installed' '--select on an absent agent'
  [ "$(cat "$agent_file")" = claude ] || fail "--select on an absent agent changed the default"
  lacks "$log" 'pkg-add' '--select on an absent agent'
  make_agent "$TMPDIR/real/bin" pi
  run_case "local qwen3-8b" select "$TMPDIR/real/bin"
  [ "$rc" -eq 0 ] || fail "--select local <model>: exited $rc"
  [ "$(cat "$agent_file")" = local ] || fail "--select local did not record local"
  [ "$(cat "$HOME/.config/omarchy/defaults/local-model")" = qwen3-8b ] || fail "--select local did not pin the model"
  rm -f "$TMPDIR/real/bin/pi"

  PKG_ADD_RC=1
  run_case pi --install "$TMPDIR/mise-bin" "$script" claude
  [ "$rc" -eq 1 ] || fail "failed pkg-add: exited $rc"
  [ "$(cat "$agent_file")" = claude ] || fail "failed pkg-add: changed default"
  lacks "$log" 'apply' 'failed pkg-add'
  PKG_ADD_RC=0
  run_case pi --install "$TMPDIR/mise-bin" "$script" claude
  [ "$rc" -eq 0 ] || fail "successful pkg-add: exited $rc"
  has "$log" 'apply pi' 'record before apply'

  [ ! -e "$real_home" ] || fail "wrote outside fixture: $real_home"
  if [ -s "$failures" ]; then
    cat "$failures" >&2
    exit 1
  fi
  touch $out
''
