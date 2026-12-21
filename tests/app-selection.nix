{ inputs, pkgs }:
# The selection writers, against the files they rewrite (#1276): enable,
# disable, catalogue-diff --add, pkg-add, the search picker's Flathub branch,
# and apply's copies into the flake. Each script is the one the vm ships,
# taken by pname, so it cannot drift from what the module builds. Every case
# runs; the failures are counted, so one red run names all of them.
let
  testLib = import ./lib.nix { inherit inputs; };
  appEnable = testLib.vmPackage "nixarchy-app-enable";
  appDisable = testLib.vmPackage "nixarchy-app-disable";
  appRemove = testLib.vmPackage "nixarchy-app-remove";
  catalogueDiff = testLib.vmPackage "nixarchy-catalogue-diff";
  pkgAdd = testLib.vmPackage "nixarchy-pkg-add";
  pkgRemove = testLib.vmPackage "nixarchy-pkg-remove";
  apply = testLib.vmPackage "nixarchy-apply";
  defaultInstall = testLib.vmPackage "nixarchy-default-install";
  search = testLib.vmPackage "nixarchy-search";
  shipped = pkgs.nixarchy-omarchy or pkgs.omarchy;
in
pkgs.runCommand "nixarchy-app-selection"
  {
    nativeBuildInputs = with pkgs; [
      coreutils
      gnugrep
      gnused
      jq
      nix
      util-linux
    ];
  }
  ''
    fails=0
    bad() { echo "  FAILED  $1"; fails=$((fails + 1)); }
    export HOME=$PWD/home XDG_CONFIG_HOME=$PWD/home/.config XDG_STATE_HOME=$PWD/home/.local/state
    mkdir -p "$XDG_CONFIG_HOME/nixarchy" "$XDG_STATE_HOME"
    file=$XDG_CONFIG_HOME/nixarchy/apps.nix
    templates=$PWD/templates
    mkdir -p "$templates"
    printf '%s\n' '{ ... }: {' '  programs.nixarchy.apps = {' '    # firefox.enable = true;  #@ firefox' '  };' '}' > "$templates/apps-template.nix"
    export NIXARCHY_TEMPLATES=$templates
    cp "$templates/apps-template.nix" "$file"
    chmod 640 "$file"
    enable=${appEnable}/bin/nixarchy-app-enable
    disable=${appDisable}/bin/nixarchy-app-disable
    remove=${appRemove}/bin/nixarchy-app-remove
    diff=${catalogueDiff}/bin/nixarchy-catalogue-diff
    pkgadd=${pkgAdd}/bin/nixarchy-pkg-add
    pkgremove=${pkgRemove}/bin/nixarchy-pkg-remove
    apply=${apply}/bin/nixarchy-apply
    definstall=${defaultInstall}/bin/nixarchy-default-install

    hypetpl=$PWD/hype-templates
    mkdir -p "$hypetpl"
    printf '%s\n' '{ ... }: {' '  programs.nixarchy.apps = {' '    # hype.enable = false;  #@ hype  # on by default' '    # firefox.enable = true;  #@ firefox' '  };' '}' > "$hypetpl/apps-template.nix"
    cp "$hypetpl/apps-template.nix" template.before
    sed 's/^    # hype.enable = false;/    hype.enable = true;/' template.before > recovery.expected
    runtime=$PWD/recovery-runtime
    mkdir -m 700 "$runtime"
    recover() { XDG_CONFIG_HOME=$1 XDG_RUNTIME_DIR=$runtime NIXARCHY_TEMPLATES=$2 "$enable" "$3"; }

    fresh=$PWD/recovery-config
    recovered=$fresh/nixarchy/apps.nix
    recover "$fresh" "$hypetpl" hype > recovery.out 2>&1 || bad "recover missing selection failed: $(cat recovery.out)"
    test -f "$recovered" && test ! -L "$recovered" && test "$(stat -c %a "$recovered")" = 600 ||
      bad 'recovery did not create a private regular selection'
    test -f "$recovered" && nix-instantiate --parse "$recovered" >/dev/null || bad 'recovery did not create a parseable selection'
    grep -qxF '    hype.enable = true;  #@ hype  # on by default' "$recovered" || bad 'recovery did not enable the default-on row'
    cmp -s recovery.expected "$recovered" || bad 'recovered selection differs beyond the requested row'
    cmp -s template.before "$hypetpl/apps-template.nix" || bad 'recovery changed the catalogue template'
    grep -qxF "enabled hype in $recovered (1 queued)" recovery.out || bad 'recovery did not report one queued app'

    concurrent=$PWD/concurrent-config
    recover "$concurrent" "$hypetpl" hype > concurrent-hype.out 2>&1 &
    hype_pid=$!
    recover "$concurrent" "$hypetpl" firefox > concurrent-firefox.out 2>&1 &
    firefox_pid=$!
    wait "$hype_pid" || bad "concurrent hype selection failed: $(cat concurrent-hype.out)"
    wait "$firefox_pid" || bad "concurrent firefox selection failed: $(cat concurrent-firefox.out)"
    grep -qxF '    hype.enable = true;  #@ hype  # on by default' "$concurrent/nixarchy/apps.nix" &&
      grep -qxF '    firefox.enable = true;  #@ firefox' "$concurrent/nixarchy/apps.nix" ||
      bad 'concurrent recovery did not keep both selections'

    refused=$PWD/refused-config
    if recover "$refused" "$PWD/missing-templates" hype > missing-template.out 2>&1; then bad 'recovery accepted a missing template'; fi
    grep -qF 'apply or rebuild with the Nixarchy module to restore it' missing-template.out &&
      test ! -e "$refused" || bad "missing template did not give rebuild guidance and leave configuration absent: $(cat missing-template.out)"
    if recover "$refused" "$hypetpl" fire > unknown-app.out 2>&1; then bad 'recovery accepted a prefix of a catalogue ID'; fi
    grep -qF "no app 'fire' in $refused/nixarchy/apps.nix or in the catalogue" unknown-app.out &&
      test ! -e "$refused" || bad "unknown ID did not give a catalogue error and leave configuration absent: $(cat unknown-app.out)"

    mkdir -p "$refused/nixarchy"
    target=$PWD/missing-link-target
    ln -s "$target" "$refused/nixarchy/apps.nix"
    if recover "$refused" "$hypetpl" hype > dangling-link.out 2>&1; then bad 'recovery accepted a dangling symlink'; fi
    grep -qF 'fix the path and try again' dangling-link.out &&
      test "$(readlink "$refused/nixarchy/apps.nix")" = "$target" && test ! -e "$target" ||
      bad "dangling symlink did not get path guidance and stay intact: $(cat dangling-link.out)"

    # A missing row is inserted, and the file keeps its mode and its inode: the
    # writers rewrite in place (#1789), so a symlinked config survives.
    sed -i '/#@ firefox/d' "$file"
    inode=$(stat -c %i "$file")
    "$enable" firefox >/dev/null || bad 'enable firefox failed'
    grep -q 'firefox.enable = true' "$file" || bad 'enable did not insert the missing row'
    test "$(stat -c %a "$file")" = 640 && test "$(stat -c %i "$file")" = "$inode" || bad 'enable did not keep the original inode and mode'

    cp "$file" already-enabled.before
    "$enable" firefox > already-enabled.out || bad 'enable failed on an already-enabled row'
    grep -qF 'firefox is already enabled' already-enabled.out && cmp -s already-enabled.before "$file" ||
      bad 'enable did not preserve the already-enabled selection'

    # A live false is a selection to turn on, including through a writable link.
    sed -i 's/firefox.enable = true/firefox.enable = false/' "$file"
    inode=$(stat -c %i "$file")
    linked=$PWD/linked-config
    mkdir -p "$linked/nixarchy"
    ln -s "$file" "$linked/nixarchy/apps.nix"
    recover "$linked" "$templates" firefox >/dev/null || bad 'enable failed through a writable symlink'
    test "$(readlink "$linked/nixarchy/apps.nix")" = "$file" &&
      test "$(stat -c %i "$file")" = "$inode" && test "$(stat -c %a "$file")" = 640 ||
      bad 'enable did not preserve the writable symlink and target inode and mode'
    grep -q 'firefox.enable = true' "$file" || bad 'enable left a false row false'
    before=$(sha256sum < "$file")
    rc=0; "$disable" 'firefox.*' >/dev/null 2>&1 || rc=$?
    test "$rc" -eq 2 && test "$(sha256sum < "$file")" = "$before" || bad 'disable accepted an invalid regex id or changed the file'
    "$disable" firefox >/dev/null || bad 'disable firefox failed'
    grep -q '# firefox.enable' "$file" || bad 'disable did not comment the row'

    # catalogue-diff must report a refusal, and a successful --add keeps the inode.
    printf '%s\n' '{ ... }: {' '  programs.nixarchy.apps = {' '  };' '}' > "$file"
    inode=$(stat -c %i "$file")
    "$diff" --add >/dev/null || bad 'catalogue-diff --add failed'
    grep -q '#@ firefox' "$file" && test "$(stat -c %i "$file")" = "$inode" &&
      test "$(stat -c %a "$file")" = 640 || bad 'catalogue-diff did not keep the original inode and mode'
    # --add writes rows as programs.nixarchy.apps.<id>; enable and disable
    # must both recognise that form (#1276 review).
    "$enable" firefox >/dev/null 2>&1 || bad 'enable failed on a full-path row'
    grep -qE '^[[:space:]]*programs\.nixarchy\.apps\.firefox\.enable = true' "$file" ||
      bad "enable did not turn on a full-path row: $(grep firefox "$file")"
    "$disable" firefox >/dev/null 2>&1 || bad 'disable failed on a full-path row'
    grep -qE '^[[:space:]]*#[[:space:]]*programs\.nixarchy\.apps\.firefox\.enable' "$file" ||
      bad "disable left a full-path row on: $(grep firefox "$file")"
    printf '%s\n' '{ ... }: {' > "$file"
    rc=0; "$diff" --add > refuse.out 2>&1 || rc=$?
    test "$rc" -ne 0 || bad 'catalogue-diff reported success after refusing a file'
    grep -q 'no closing brace' refuse.out || bad "catalogue-diff refused without saying why: $(cat refuse.out)"

    # Every name redirected to a curated app is an unsuccessful pkg-add.
    printf '%s\n' '{ ... }: {' '}' > "$file"
    rc=0; "$pkgadd" firefox > pkgadd.out 2>&1 || rc=$?
    test "$rc" -ne 0 || bad 'pkg-add reported success for a redirected name'
    grep -q 'curated' pkgadd.out || bad "pkg-add failed for some other reason: $(cat pkgadd.out)"

    hypeoff='^[[:space:]]*(programs\.nixarchy\.apps\.)?hype\.enable[[:space:]]*=[[:space:]]*false'
    # A full-path row sits outside the block, where catalogue-diff --add writes it.
    start() { printf '%s\n' '{ ... }: {' '  programs.nixarchy.apps = {' "    $1" '  };' "  $2" '}' > "$file"; }
    offcase() {
      NIXARCHY_TEMPLATES=$hypetpl "$disable" hype >/dev/null || bad "disable hype failed from: $1"
      grep -qE "$hypeoff" "$file" || bad "disable hype left no live false from: $1"
      nix-instantiate --parse "$file" >/dev/null || bad "disable hype broke the file from: $1"
    }
    start 'hype.enable = true;  #@ hype' ""; offcase 'live true'
    start '# hype.enable = true;  #@ hype' ""; offcase 'old commented row'
    start '# hype.enable = false;  #@ hype  # on by default' ""; offcase 'new commented row'
    start "" 'programs.nixarchy.apps.hype.enable = true;  #@ hype'; offcase 'full-path row'
    start "" ""; offcase 'absent row'

    fzf() { cat > "$PWD/offered"; }
    export -f fzf
    start '# hype.enable = false;  #@ hype  # on by default' ""
    : > offered; PATH=${appDisable}/bin:$PATH "$remove" >/dev/null || bad 'remove failed on commented hype'
    grep -qP '^app\thype$' offered || bad 'remove did not offer default-on hype'
    NIXARCHY_TEMPLATES=$hypetpl "$disable" hype >/dev/null || bad 'disable hype before remove failed'
    : > offered; PATH=${appDisable}/bin:$PATH "$remove" >/dev/null || bad 'remove failed on disabled hype'
    if grep -qP '^app\thype$' offered; then bad 'remove offered disabled hype'; fi

    printf '%s\n' '{ ... }: {' '  programs.nixarchy.apps = {' '    hype.enable = false;  #@ hype' '    omacut.enable = true;  #@ omacut' '    # signed.enable = true;  #@ signed' '  };' '  programs.nixarchy.apps.firefox.enable = true;  #@ firefox' '}' > "$file"
    NIXARCHY_TEMPLATES=$hypetpl "$disable" omacut > disable.out || bad 'disable omacut failed'
    grep -qF '(1 still enabled)' disable.out || bad 'disable count included hype or missed full-path firefox'
    "$enable" signed > enable.out || bad 'enable signed failed'
    grep -qF '(2 queued)' enable.out || bad 'enable count included hype or missed full-path firefox'

    sed -n '/^mark_live() {/,/^}/p' ${search}/bin/nixarchy-search > mark-live-function
    grep -q 'mark_live()' mark-live-function || { echo 'mark_live function extraction failed' >&2; exit 1; }
    source mark-live-function
    start 'hype.enable = false;  #@ hype' ""
    mark_live "$file" app > live.out
    if grep -q hype live.out; then bad 'mark_live selected a false row'; fi
    start 'hype.enable = true;  #@ hype' ""
    mark_live "$file" app > live.out
    grep -qP '^app\thype$' live.out || bad 'mark_live missed a true row'

    export NIX_STATE_DIR=$PWD/nix-state NIX_LOG_DIR=$PWD/nix-state
    mkdir -p nix-state
    start "" ""
    sed -i -e '1s/{ \.\.\. }/{ pkgs, ... }/' -e '/^}$/i\  # keep me' "$file"
    "$pkgadd" kdePackages.kdenlive >/dev/null || bad 'pkg-add kdenlive failed'
    grep -qF 'kdePackages.kdenlive  #@pkg kdePackages.kdenlive' "$file" || bad 'pkg-add did not write kdenlive'
    nix-instantiate --parse "$file" >/dev/null || bad 'pkg-add wrote invalid Nix'
    "$pkgremove" kdePackages.kdenlive >/dev/null || bad 'pkg-remove kdenlive failed'
    if grep -qF '#@pkg kdePackages.kdenlive' "$file"; then bad 'pkg-remove left kdenlive'; fi
    grep -qF '# keep me' "$file" || bad 'pkg-remove changed an unrelated line'

    # pkg-add writes the real file once, under the lock, and only if it is
    # still what it started from (#1789). Edited meanwhile: refused, edit intact.
    # A holder keeps pkg-add waiting at its lock, so the edit lands before the commit.
    lock=$XDG_STATE_HOME/nixarchy/applied/lock
    mkdir -p "$(dirname "$lock")"
    ( exec 8>>"$lock"; flock 8; exec sleep 30 ) &
    holder=$!
    sleep 1
    "$pkgadd" kdePackages.kdenlive > commit.out 2>&1 &
    addpid=$!
    sleep 1
    printf '%s\n' '  # edited meanwhile' >> "$file"
    kill "$holder"; wait "$holder" 2>/dev/null || true
    rc=0; wait "$addpid" || rc=$?
    test "$rc" -eq 75 && grep -qF 'changed while pkg-add was running' commit.out &&
      grep -qF '# edited meanwhile' "$file" && ! grep -qF '#@pkg kdePackages.kdenlive' "$file" ||
      bad "pkg-add overwrote an edit made while it ran: rc=$rc $(cat commit.out)"

    # Answering n at "Write this?" under a PTY: the file has not been touched
    # before the answer, and is not after it either.
    sed -i '/#@pkg kdePackages.kdenlive/d' "$file"
    cp "$file" pty.before
    mkfifo pty.in
    script -qec "$pkgadd kdePackages.kdenlive" /dev/null < pty.in > pty.out 2>&1 &
    ptypid=$!
    exec 7>pty.in
    for _ in $(seq 120); do grep -qF '[Y/n]' pty.out && break; sleep 0.5; done
    if grep -qF '[Y/n]' pty.out; then
      cmp -s pty.before "$file" || bad 'pkg-add wrote the file before the prompt was answered'
    else
      bad "pkg-add never reached the [Y/n] prompt: $(cat pty.out)"
      kill "$ptypid" 2>/dev/null || true
    fi
    printf 'n\n' >&7
    exec 7>&-
    wait "$ptypid" || true
    cmp -s pty.before "$file" || bad 'pkg-add changed the file after n'

    # Extract the shipped Flathub function. Replace only the terminal read;
    # the query is fixed and fzf/curl stay stubbed, so this needs no network.
    sed -n '/^flathub_search() {/,/^}/p' ${search}/bin/nixarchy-search \
      | sed 's@< /dev/tty@<<<"query"@' > flathub-function
    grep -q 'flathub_search()' flathub-function || { echo 'Flathub function extraction failed' >&2; exit 1; }
    # The runtime's index is tab-separated, including a curated Flathub ID.
    printf 'flatpak\torg.example.App\tExample\t\t\t\n' > index.tsv
    index=$PWD/index.tsv
    curl() { printf '%s\n' '{"hits":[{"app_id":"org.example.App","name":"Example","summary":"Example"}]}'; }
    fzf() { cat; }
    nixarchy-service-enable() { printf '%s\n' "$1" > enabled-id; }
    source flathub-function
    flathub_search >/dev/null || true
    test "$(cat enabled-id)" = org.example.App || bad 'Flathub exact match did not reach service-enable'

    # Apply must preserve a draft edited in the flake and stop before switch.
    printf '%s\n' '{ ... }: {' '}' > "$file"
    mkdir -p "$XDG_CONFIG_HOME/nixarchy/packages" flake
    printf '%s\n' 'source draft' > "$XDG_CONFIG_HOME/nixarchy/packages/sample.nix"
    nixarchy-branch-guard() { :; }
    nh() {
      flock -n "$XDG_STATE_HOME/nixarchy/applied/lock" true && {
        echo 'apply released its lock before switch' >&2; return 1;
      }
      echo switched > switched
    }
    export -f nixarchy-branch-guard nh
    NIXARCHY_FLAKE=$PWD/flake "$apply" --yes --no-preview >/dev/null || bad 'apply failed'
    test -f switched && test -f flake/nixarchy/packages/sample.nix || bad 'apply did not copy the draft and switch'
    inode=$(stat -c %i flake/nixarchy/apps.nix)
    printf '%s\n' '{ ... }: { # changed' '}' > "$file"
    NIXARCHY_FLAKE=$PWD/flake "$apply" --yes --no-preview >/dev/null || bad 'apply failed'
    test "$(stat -c %i flake/nixarchy/apps.nix)" != "$inode" &&
      test "$(stat -c %a flake/nixarchy/apps.nix)" = 644 || bad "apply did not rename the flake copy with its mode plus a+r (got $(stat -c %a flake/nixarchy/apps.nix))"
    # #2367: nh reads a root-owned flake as the user, so a private source or
    # an earlier 0600 copy must still come out readable by everyone.
    chmod 600 "$file" flake/nixarchy/apps.nix flake/nixarchy-apps.nix
    printf '%s\n' '{ ... }: { # private' '}' > "$file"
    printf '%s\n' 'private draft' > "$XDG_CONFIG_HOME/nixarchy/packages/private.nix"
    chmod 600 "$XDG_CONFIG_HOME/nixarchy/packages/private.nix"
    NIXARCHY_FLAKE=$PWD/flake "$apply" --yes --no-preview >/dev/null || bad 'apply failed'
    test "$(stat -c %a flake/nixarchy/apps.nix)" = 644 || bad "apply left a 0600 flake copy at $(stat -c %a flake/nixarchy/apps.nix)"
    test "$(stat -c %a flake/nixarchy/packages/private.nix)" = 644 || bad "apply copied a 0600 draft as $(stat -c %a flake/nixarchy/packages/private.nix)"
    test "$(stat -c %a flake/nixarchy-apps.nix)" = 644 || bad "apply rewrote a 0600 shim as $(stat -c %a flake/nixarchy-apps.nix)"
    # Unchanged contents skip the copy; an earlier 0600 copy must still be repaired.
    chmod 600 flake/nixarchy/apps.nix flake/nixarchy/packages/private.nix
    NIXARCHY_FLAKE=$PWD/flake "$apply" --yes --no-preview >/dev/null || bad 'apply failed'
    test "$(stat -c %a flake/nixarchy/apps.nix)" = 644 || bad "apply left an unchanged 0600 flake copy at $(stat -c %a flake/nixarchy/apps.nix)"
    test "$(stat -c %a flake/nixarchy/packages/private.nix)" = 644 || bad "apply left an unchanged 0600 draft at $(stat -c %a flake/nixarchy/packages/private.nix)"
    chmod 640 "$file"
    # A copy owned by someone else cannot be chmodded without root, so run
    # make_readable on its own with a chmod that is refused, as it would be.
    sed -n '/^make_readable() {/,/^}/p' "$apply" > make-readable.sh
    grep -q '^make_readable() {' make-readable.sh || { echo 'make_readable is not in nixarchy-apply any more' >&2; exit 1; }
    (
      . ./make-readable.sh
      chmod() { return 1; }
      replace_file() { echo replaced > "$2"; }
      echo kept > shared.nix && command chmod 644 shared.nix
      make_readable src shared.nix && [ "$(cat shared.nix)" = kept ] || echo 'a readable copy we may not chmod failed apply or was replaced' > mr.bad
      echo kept > private.nix && command chmod 600 private.nix
      make_readable src private.nix && [ "$(cat private.nix)" = replaced ] || echo 'an unreadable copy we may not chmod was not replaced' >> mr.bad
    )
    [ ! -e mr.bad ] || bad "$(cat mr.bad)"
    printf '%s\n' 'edited in flake' > flake/nixarchy/packages/sample.nix
    rm switched
    rc=0; NIXARCHY_FLAKE=$PWD/flake "$apply" --yes --no-preview >/dev/null 2>&1 || rc=$?
    test "$rc" -ne 0 && test ! -f switched && grep -q 'edited in flake' flake/nixarchy/packages/sample.nix || bad 'apply overwrote an edited draft or switched anyway'
    # No record yet (the first apply after the edited-draft check arrived) is
    # not an edit: a draft changed in ~/.config, where drafts live, applies.
    rm -f "$XDG_STATE_HOME"/nixarchy/applied/[0-9a-f]*
    printf '%s\n' 'edited at the source' > "$XDG_CONFIG_HOME/nixarchy/packages/sample.nix"
    NIXARCHY_FLAKE=$PWD/flake "$apply" --yes --no-preview >/dev/null 2>&1 &&
      grep -q 'edited at the source' flake/nixarchy/packages/sample.nix ||
      bad 'apply refused a draft edited at its source because no record existed yet'

    # A --yes run (the panel's detached unit) must not wait on another apply,
    # which may be sitting at a prompt with nobody there.
    flock "$XDG_STATE_HOME/nixarchy/applied/lock" sleep 30 &
    holder=$!
    sleep 1
    rc=0; NIXARCHY_FLAKE=$PWD/flake timeout 10 "$apply" --yes --no-preview > lock.out 2>&1 || rc=$?
    kill "$holder" 2>/dev/null || true
    test "$rc" -eq 1 && grep -q 'a write or another apply is running (it may be waiting at a prompt)' lock.out ||
      bad "a --yes apply waited on (or ignored) a held lock: rc=$rc $(cat lock.out)"

    # Without --yes it waits, and says so. Bounded, so a bug cannot hang the build.
    lock=$XDG_STATE_HOME/nixarchy/applied/lock
    ( exec 8>>"$lock"; flock 8; exec sleep 30 ) &
    holder=$!
    sleep 1
    NIXARCHY_FLAKE=$PWD/flake timeout 60 "$apply" --no-preview < /dev/null > wait.out 2>&1 &
    waiter=$!
    sleep 2
    grep -q 'waiting for a write or another apply to finish' wait.out ||
      bad "an interactive apply did not say it was waiting: $(cat wait.out)"
    kill "$holder"; wait "$holder" 2>/dev/null || true
    wait "$waiter" || true

    # app-remove stops with 75 when a writer is refused, and says what it did.
    printf '%s\n' '{ ... }: {' '  programs.nixarchy.apps = {' '    firefox.enable = true;  #@ firefox' '  };' '}' > "$file"
    cp "$file" remove.before
    ( exec 8>>"$lock"; flock 8; exec sleep 30 ) &
    holder=$!
    sleep 1
    rc=0
    FZF_DEFAULT_OPTS=--filter=firefox PATH=${appDisable}/bin:$PATH timeout 60 "$remove" > remove.out 2>&1 || rc=$?
    kill "$holder"; wait "$holder" 2>/dev/null || true
    test "$rc" -eq 75 && grep -q 'nixarchy-app-disable was refused; removed so far: nothing' remove.out &&
      cmp -s "$file" remove.before ||
      bad "app-remove did not stop with 75 and report: rc=$rc $(cat remove.out)"

    # ---- nixarchy-default-install (#1623) ---------------------------------
    defbin=$PWD/defbin
    mkdir -p "$defbin"
    ln -s "$enable" "$defbin/nixarchy-app-enable"
    printf '%s\n' '#!${pkgs.bash}/bin/bash' 'echo apply >> "$APPLY_CALLS"' > "$defbin/nixarchy-apply"
    chmod +x "$defbin/nixarchy-apply"
    export APPLY_CALLS=$PWD/apply.calls

    def_row() {
      case "$1:$2" in
        browser:chrome) echo chrome ;;
        browser:edge) echo edge ;;
        browser:firefox) echo firefox ;;
        browser:zen) echo zen ;;
        editor:code) echo vscode ;;
        editor:cursor) echo cursor ;;
        editor:zed) echo zed ;;
        editor:helix) echo helix ;;
        editor:vim) echo vim ;;
        editor:emacs) echo emacs ;;
        *) echo "" ;;
      esac
    }
    def_refused() {
      case "$1:$2" in
        browser:brave | browser:brave-origin | browser:chromium | browser:ladybird | editor:sublime_text | editor:nvim | editor:plain) return 0 ;;
        *) return 1 ;;
      esac
    }

    printf '%s\n' '{ ... }: {' '  programs.nixarchy.apps = {' \
      '    # chrome.enable = true;  #@ chrome' \
      '    # edge.enable = true;  #@ edge' \
      '    # firefox.enable = true;  #@ firefox' \
      '    # zen.enable = true;  #@ zen' \
      '    # vscode.enable = true;  #@ vscode' \
      '    # cursor.enable = true;  #@ cursor' \
      '    # zed.enable = true;  #@ zed' \
      '    # helix.enable = true;  #@ helix' \
      '    # vim.enable = true;  #@ vim' \
      '    # emacs.enable = true;  #@ emacs' \
      '  };' '}' > "$templates/apps-template.nix"

    for kind in browser editor; do
      setter=${shipped}/share/omarchy/bin/omarchy-default-$kind
      args=$(sed -n 's/^# omarchy:args=\[\(.*\)\]$/\1/p' "$setter" | tr '|' ' ')
      test -n "$args" || { echo "omarchy-default-$kind has no omarchy:args line" >&2; exit 1; }
      for sel in $args; do
        if def_refused "$kind" "$sel"; then
          continue
        fi
        row=$(def_row "$kind" "$sel")
        if [ -z "$row" ]; then
          bad "omarchy-default-$kind omarchy:args names '$sel', which is in neither the map nor the refused list"
          continue
        fi
        cp "$templates/apps-template.nix" "$file"
        rm -rf "$XDG_STATE_HOME/nixarchy"
        : > "$APPLY_CALLS"
        cmd="cmd-$sel"
        rc=0; PATH=$defbin:$PATH "$definstall" "$kind" "$sel" "$cmd" > def.out 2>&1 || rc=$?
        test "$rc" -eq 0 || bad "default-install $kind $sel exited $rc: $(cat def.out)"
        grep -qE "^[[:space:]]*$row\.enable = true;  #@ $row" "$file" ||
          bad "default-install $kind $sel did not enable $row"
        pending=$XDG_STATE_HOME/nixarchy/pending-default-$kind
        test -f "$pending" && test "$(cat "$pending")" = "$(printf '%s\n%s' "$sel" "$cmd")" ||
          bad "default-install $kind $sel did not write pending-default-$kind"
        test "$(wc -l < "$APPLY_CALLS")" -eq 1 ||
          bad "default-install $kind $sel did not exec nixarchy-apply once"
      done
    done

    refuse_case() {
      local script=$1 kind=$2 sel=$3 reason=$4
      cp "$templates/apps-template.nix" "$file"
      rm -rf "$XDG_STATE_HOME/nixarchy"
      : > "$APPLY_CALLS"
      local before rc=0
      before=$(sha256sum < "$file")
      PATH=$defbin:$PATH "$script" "$kind" "$sel" "cmd-$sel" > refuse.out 2>&1 || rc=$?
      test "$rc" -eq 1 || bad "default-install $kind $sel exited $rc (want 1)"
      grep -qF "$reason" refuse.out || bad "default-install $kind $sel did not print '$reason': $(cat refuse.out)"
      test "$(sha256sum < "$file")" = "$before" || bad "default-install $kind $sel changed apps.nix on refusal"
      test ! -e "$XDG_STATE_HOME/nixarchy/pending-default-$kind" || bad "default-install $kind $sel wrote pending file on refusal"
      test ! -s "$APPLY_CALLS" || bad "default-install $kind $sel called nixarchy-apply on refusal"
    }

    refuse_case "$definstall" browser brave-origin "AUR-only"
    refuse_case "$definstall" browser brave "nixpkgs removed Brave"
    refuse_case "$definstall" browser ladybird "nixpkgs installs Ladybird"
    refuse_case "$definstall" editor sublime_text "sublimetext4 broken"
    refuse_case "$definstall" browser chromium "already ships in the session"
    refuse_case "$definstall" editor nvim "already ships in the session"

    sed 's/allowunfree=true/allowunfree=false/' "$definstall" > "$PWD/definstall-nofree"
    chmod +x "$PWD/definstall-nofree"
    refuse_case "$PWD/definstall-nofree" browser chrome "needs programs.nixarchy.allowUnfree = true"
    refuse_case "$PWD/definstall-nofree" editor code "needs programs.nixarchy.allowUnfree = true"

    # --settle: command present and setter succeeds -> file gone (the setter removes it).
    settlebin=$PWD/settlebin
    mkdir -p "$settlebin"
    for kind in browser editor; do
      printf '%s\n' '#!${pkgs.bash}/bin/bash' \
        'echo "'"$kind"' $*" >> "$SETTLE_CALLS"' \
        'if [ "''${SETTLE_FAIL:-0}" = 1 ]; then exit 1; fi' \
        'rm -f "$XDG_STATE_HOME/nixarchy/pending-default-'"$kind"'"' \
        > "$settlebin/omarchy-default-$kind"
      chmod +x "$settlebin/omarchy-default-$kind"
    done
    export SETTLE_CALLS=$PWD/settle.calls

    mkdir -p "$XDG_STATE_HOME/nixarchy"
    printf '%s\n' firefox firefox > "$XDG_STATE_HOME/nixarchy/pending-default-browser"
    printf '%s\n' helix helix > "$XDG_STATE_HOME/nixarchy/pending-default-editor"
    printf '%s\n' '#!${pkgs.bash}/bin/bash' 'exit 0' > "$settlebin/firefox"
    printf '%s\n' '#!${pkgs.bash}/bin/bash' 'exit 0' > "$settlebin/hx"
    chmod +x "$settlebin/firefox" "$settlebin/hx"
    : > "$SETTLE_CALLS"
    rc=0; PATH=$settlebin:$PATH "$definstall" --settle > settle.out 2>&1 || rc=$?
    test "$rc" -eq 0 &&
      test ! -e "$XDG_STATE_HOME/nixarchy/pending-default-browser" &&
      test ! -e "$XDG_STATE_HOME/nixarchy/pending-default-editor" &&
      grep -qFx 'browser firefox' "$SETTLE_CALLS" &&
      grep -qFx 'editor helix' "$SETTLE_CALLS" ||
      bad "--settle with commands present did not settle both defaults: rc=$rc $(cat settle.out) calls=$(cat "$SETTLE_CALLS")"

    # Setter exits 1 -> file stays, says so, rc 1.
    printf '%s\n' firefox firefox > "$XDG_STATE_HOME/nixarchy/pending-default-browser"
    : > "$SETTLE_CALLS"
    rc=0; SETTLE_FAIL=1 PATH=$settlebin:$PATH "$definstall" --settle > settle.out 2>&1 || rc=$?
    test "$rc" -eq 1 &&
      test -f "$XDG_STATE_HOME/nixarchy/pending-default-browser" &&
      grep -qF 'remains pending' settle.out ||
      bad "--settle when setter fails did not keep file and exit 1: rc=$rc $(cat settle.out)"

    # Command missing -> setter not called, file gone, rc 0.
    rm -f "$settlebin/firefox" "$settlebin/hx"
    printf '%s\n' firefox firefox > "$XDG_STATE_HOME/nixarchy/pending-default-browser"
    printf '%s\n' helix helix > "$XDG_STATE_HOME/nixarchy/pending-default-editor"
    : > "$SETTLE_CALLS"
    rc=0; PATH=$settlebin:$PATH "$definstall" --settle > settle.out 2>&1 || rc=$?
    test "$rc" -eq 0 &&
      test ! -e "$XDG_STATE_HOME/nixarchy/pending-default-browser" &&
      test ! -e "$XDG_STATE_HOME/nixarchy/pending-default-editor" &&
      test ! -s "$SETTLE_CALLS" &&
      grep -qF 'did not provide firefox' settle.out &&
      grep -qF 'did not provide helix' settle.out ||
      bad "--settle with missing commands called setter or kept file: rc=$rc $(cat settle.out) calls=$(cat "$SETTLE_CALLS")"

    # No file -> silent 0.
    : > "$SETTLE_CALLS"
    rc=0; PATH=$settlebin:$PATH "$definstall" --settle > settle.out 2>&1 || rc=$?
    test "$rc" -eq 0 && test ! -s settle.out && test ! -s "$SETTLE_CALLS" ||
      bad "--settle with no pending file was not silent 0: rc=$rc $(cat settle.out)"

    [ "$fails" = 0 ] || { echo "$fails case(s) failed (#1276)" >&2; exit 1; }
    echo "app-selection: every case passed"
    mkdir -p "$out"
  ''
