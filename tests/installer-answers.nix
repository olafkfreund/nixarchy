{ pkgs, installScript }:
# read_answers, resolve_answers and the secret-handling lines around them
# (#1079): a `#` in a password is data, no secret reaches argv, the fetched
# copy is removed on a refused read, and https cannot redirect to http. The
# nmcli half is proven against a real radio in checks.wifi-hwsim.
pkgs.runCommand "nixarchy-installer-answers"
  {
    nativeBuildInputs = [
      pkgs.gnugrep
      pkgs.gnused
      pkgs.diffutils
      pkgs.mkpasswd
      pkgs.nix
    ];
  }
  ''
    sed -n '/^read_answers()/,/^}/p' ${installScript} > ra.sh
    grep -q '^read_answers()' ra.sh || { echo "read_answers is not in install.sh any more" >&2; exit 1; }
    sed -n '/^sha512_matches()/,/^}/p' ${installScript} >> ra.sh
    grep -q '^sha512_matches()' ra.sh || { echo "sha512_matches is not in install.sh any more" >&2; exit 1; }
    sed -n '/^resolve_answers()/,/^}/p' ${installScript} > rs.sh
    grep -q '^resolve_answers()' rs.sh || { echo "resolve_answers is not in install.sh any more" >&2; exit 1; }
    sed -n '/^validate_answers()/,/^}/p' ${installScript} > va.sh
    grep -q '^validate_answers()' va.sh || { echo "validate_answers is not in install.sh any more" >&2; exit 1; }
    for fn in set_keyboard xkb_for_keymap ask_keymap; do
      sed -n "/^$fn()/,/^}/p" ${installScript} >> va.sh
      grep -q "^$fn()" va.sh || { echo "$fn is not in install.sh any more" >&2; exit 1; }
    done
    sed -n '/^subst()/,/^}/p' ${installScript} >> va.sh
    sed -n '/^substitute_host_files()/,/^}/p' ${installScript} >> va.sh
    for fn in password_moved_char ask_password load_repo_keymap; do
      sed -n "/^$fn()/,/^}/p" ${installScript} >> pw.sh
      grep -q "^$fn()" pw.sh || { echo "$fn is not in install.sh any more" >&2; exit 1; }
    done
    printf 'German\tde-latin1\tde\t\t\nSwedish\tfi\tse\t\t\n' > menu
    printf 'de de pc105 - -\nru ru pc105 winkeys -\nbg bg,us pc105 ,phonetic -\n' > model-map

    fails=0
    failed() { echo "  FAILED  $1"; fails=$((fails + 1)); }
    ok() { echo "  ok      $1"; }

    # Each run: one secret, so mkpasswd is called once. argv and stdin to files.
    run() { # run <answers file>
      rm -f argv.log stdin.log got
      (
        . ./ra.sh
        mkpasswd() { printf '%s\n' "$*" >> argv.log; cat > stdin.log; echo HASHED; }
        device="" disk_mode="" encrypt="" luks_passphrase="" hostname="" username=""
        password_hash="" build_store_choice="" recovery_hash="" timezone="" keymap=""
        read_answers "$1"
        printf '%s|%s|%s|%s|%s|%s' "$hostname" "$disk_mode" "$keymap" "$password_hash" "$luks_passphrase" "$recovery_hash" > got
      ) > run.out 2>&1 || { failed "read_answers refused $1"; sed 's/^/            /' run.out; }
    }

    printf '%s\n' '# a comment' '   # an indented comment' 'hostname=box' 'disk_mode=whole   # or free' 'password=p#ss word ' > a1
    printf 'keymap=us\r\n' >> a1
    run a1
    printf '%s' 'box|whole|us|HASHED|p#ss word |' > want1
    if cmp -s want1 got; then ok "comments, CRLF, a trailing comment, and a # inside the password"; else failed "a1 parsed as: $(cat got)"; fi
    printf '%s' 'p#ss word ' > want-pw
    if cmp -s want-pw stdin.log; then ok "mkpasswd got the password on stdin, verbatim"; else failed "mkpasswd stdin was: $(cat stdin.log)"; fi
    if grep -qF 'p#ss' argv.log; then failed "the password is in mkpasswd's argv: $(cat argv.log)"; else ok "the password is not in mkpasswd's argv"; fi

    printf '%s\n' 'recovery_passphrase=r#cover ' > a2
    run a2
    printf '%s' 'r#cover ' > want-rc
    if cmp -s want-rc stdin.log; then ok "the recovery passphrase reaches mkpasswd on stdin, verbatim"; else failed "recovery stdin was: $(cat stdin.log)"; fi
    if grep -qF 'r#cover' argv.log; then failed "the recovery passphrase is in mkpasswd's argv"; fi

    # The P1 guard: the old manual's `password=hunter2   # plaintext` must be
    # refused, not installed with the comment inside the password.
    printf '%s\n' 'password=hunter2   # plaintext' > a3
    if ( . ./ra.sh; mkpasswd() { echo HASHED; }; read_answers a3 ) > a3.out 2>&1; then
      failed "a secret with a trailing comment was accepted (P1 guard)"
    elif grep -q 'trailing comment' a3.out; then
      ok "a secret with a trailing comment is refused"
    else
      failed "a3 refused for the wrong reason: $(cat a3.out)"
    fi

    printf '%s\n' 'password=same' 'recovery_passphrase=same' > a4
    if ( . ./ra.sh; read_answers a4 ) > a4.out 2>&1; then
      failed "equal password and recovery_passphrase were accepted"
    elif grep -q 'must differ' a4.out; then
      ok "equal password and recovery_passphrase are refused"
    else
      failed "equal plaintexts refused for the wrong reason: $(cat a4.out)"
    fi

    hash=$(printf '%s' same | mkpasswd -m sha-512 -S testsalt -s)
    printf '%s\n' "password_hash=$hash" 'recovery_passphrase=same' > a5
    if ( . ./ra.sh; read_answers a5 ) > a5.out 2>&1; then
      failed "recovery_passphrase reused password_hash"
    elif grep -q 'must differ' a5.out; then
      ok "recovery_passphrase cannot reuse a SHA-512 password_hash"
    else
      failed "mixed hash refused for the wrong reason: $(cat a5.out)"
    fi
    printf '%s\n' 'password=same' "recovery_hash=$hash" > a6
    if ( . ./ra.sh; read_answers a6 ) > a6.out 2>&1; then
      failed "password reused recovery_hash"
    elif grep -q 'must differ' a6.out; then
      ok "password cannot reuse a SHA-512 recovery_hash"
    else
      failed "reverse mixed hash refused for the wrong reason: $(cat a6.out)"
    fi
    rounds_hash=$(printf '%s' same | mkpasswd -m sha-512 -S testsalt -R 10000 -s)
    printf '%s\n' "password_hash=$rounds_hash" 'recovery_passphrase=same' > a7
    if ( . ./ra.sh; read_answers a7 ) > a7.out 2>&1; then
      failed "recovery_passphrase reused a password_hash with explicit rounds"
    elif grep -q 'must differ' a7.out; then
      ok "SHA-512 hashes with explicit rounds are checked"
    else
      failed "rounds hash refused for the wrong reason: $(cat a7.out)"
    fi
    # A valid $6$ whose salt mkpasswd will not take must refuse, not read as
    # "no match" and let a reused passphrase through (#1274 review).
    printf '%s\n' 'password_hash=$6$abc$x' 'recovery_passphrase=same' > a8
    if ( . ./ra.sh; read_answers a8 ) > a8.out 2>&1; then
      failed "a short-salt password_hash skipped the reuse check"
    elif grep -q 'cannot be checked' a8.out; then
      ok "a salt mkpasswd cannot re-derive is refused, not passed"
    else
      failed "short salt refused for the wrong reason: $(cat a8.out)"
    fi

    (
      . ./va.sh
      function [() { if builtin [ "$1" = ! ] && builtin [ "$2" = -b ]; then return 1; fi; builtin [ "$@"; }
      boot_medium() { echo /dev/installer-medium; }
      lsblk() { echo disk; }
      disk_under_floor() { return 1; }
      free_space_possible() { return 0; }
      validate_hostname() { return 0; }
      validate_username() { return 0; }
      validate_timezone() { return 0; }
      validate_keymap() { return 0; }
      from_host_exists=false device=/dev/installer-medium disk_mode=whole encrypt=no
      hostname=box username=user password_hash='$6$test$hash' recovery_hash=
      timezone=UTC keymap=us build_store_choice=auto
      validate_answers
    ) > boot.out 2>&1 && failed "the boot medium was accepted as the install device"
    if grep -q 'medium this installer booted from' boot.out; then ok "the boot medium is refused"; else failed "boot medium refusal gave: $(cat boot.out)"; fi

    (
      . ./va.sh
      from_host_exists=true password_hash=oops disk_mode=whole
      validate_answers
    ) > from.out 2>&1 && failed "--from accepted a plaintext password_hash"
    if grep -q 'not a crypt(3) hash' from.out; then ok "--from refuses a non-hash password_hash"; else failed "--from refusal gave: $(cat from.out)"; fi

    # image=yes (#2158): the published image refuses every credential, and
    # an answers file without any installs with encryption off.
    image_answers() ( # <extra assignments>
      . ./va.sh
      function [() { if builtin [ "$1" = ! ] && builtin [ "$2" = -b ]; then return 1; fi; builtin [ "$@"; }
      boot_medium() { :; }
      lsblk() { echo disk; }
      disk_under_floor() { return 1; }
      validate_hostname() { :; }
      validate_timezone() { :; }
      validate_keymap() { :; }
      xkb_for_keymap() { echo us; }
      set_keyboard() { :; }
      image=true from_repo="" from_host_exists=false device=/dev/test disk_mode=whole encrypt=""
      hostname=box username="" password_hash="" recovery_hash="" luks_passphrase=""
      timezone=UTC keymap=us build_store_choice=auto
      eval "$1"
      validate_answers
      printf 'encrypt=%s\n' "$encrypt"
    )
    image_answers "username=user password_hash='\$6\$x' recovery_hash='\$6\$y' luks_passphrase=z encrypt=yes from_repo=https://x" > image-refused.out 2>&1 &&
      failed "image=yes accepted credentials"
    for why in 'username: refused' 'password: refused' 'recovery: refused' 'luks_passphrase: refused' 'encrypt: must be no' 'image: --from'; do
      if grep -qF "$why" image-refused.out; then ok "image=yes: $why"; else failed "image=yes did not say '$why': $(cat image-refused.out)"; fi
    done
    if image_answers "" > image-ok.out 2>&1 && grep -qx 'encrypt=false' image-ok.out; then
      ok "image=yes with no account installs unencrypted"
    else failed "image=yes with no credentials: $(cat image-ok.out)"; fi
    printf 'image=maybe\n' > a-image
    if ( . ./ra.sh; read_answers a-image ) > a-image.out 2>&1; then failed "image=maybe was accepted"
    elif grep -q 'image must be yes or no' a-image.out; then ok "image must be yes or no"
    else failed "image=maybe refused for the wrong reason: $(cat a-image.out)"; fi

    # The answers path reads the menu first, then systemd's map, then falls back to US.
    for item in 'de-latin1|de|' 'de|de|' 'ru|us,ru|,winkeys' 'bg|us,bg|'; do
      IFS='|' read -r cmap want_layout want_variant <<<"$item"
      got=$(
        . ./va.sh
        UI_KEYMAPS=$PWD/menu KBD_MODEL_MAP=$PWD/model-map NONLATIN='ru bg'
        xkb=$(xkb_for_keymap "$cmap") || exit 2
        set_keyboard "$xkb"
        printf '%s|%s' "$xkb_layout" "$xkb_variant"
      )
      if [ "$got" = "$want_layout|$want_variant" ]; then ok "$cmap maps to $got"; else failed "$cmap mapped to $got"; fi
    done

    # Exercise the validation path, including its summary and unreadable-table refusal.
    answers_keyboard() (
      . ./va.sh
      UI_KEYMAPS=$1 KBD_MODEL_MAP=$PWD/model-map NONLATIN='ru bg'
      function [() { if builtin [ "$1" = ! ] && builtin [ "$2" = -b ]; then return 1; fi; builtin [ "$@"; }
      boot_medium() { :; }
      lsblk() { echo disk; }
      disk_under_floor() { return 1; }
      validate_hostname() { :; }
      validate_username() { :; }
      validate_timezone() { :; }
      validate_keymap() { :; }
      from_host_exists=false device=/dev/test disk_mode=whole encrypt=no
      hostname=box username=user password_hash='$6$test$hash' recovery_hash=
      timezone=UTC keymap=nosuch build_store_choice=auto
      validate_answers
      printf 'layout=%s variant=%s\n' "$xkb_layout" "$xkb_variant"
    )
    if answers_keyboard "$PWD/menu" > fallback.out 2>&1 &&
      grep -qF 'Desktop keyboard: us (no XKB equivalent of nosuch)' fallback.out &&
      grep -qF 'layout=us variant=' fallback.out; then
      ok "unknown keymap falls back to US and says so"
    else failed "unknown keymap fallback: $(cat fallback.out)"; fi
    if answers_keyboard "$PWD/missing-menu" > missing.out 2>&1; then
      failed "unreadable keymap table was accepted"
    elif grep -qF 'cannot read the keymap tables' missing.out; then
      ok "unreadable keymap table is refused"
    else failed "unreadable table refused for the wrong reason: $(cat missing.out)"; fi

    (
      . ./va.sh
      UI_KEYMAPS=$PWD/menu
      ui_screen() { :; }
      ui_widget_height() { echo 8; }
      ui_gum_pad() { echo 0; }
      gum() { if [ "$1" = choose ]; then echo Swedish; else return 0; fi; }
      loadkeys() { :; }
      ask_keymap
      printf '%s|%s' "$keymap" "$xkb_layout"
    ) > swedish.out
    if [ "$(cat swedish.out)" = 'fi|se' ]; then ok "Swedish menu row supplies se"; else failed "Swedish menu gave $(cat swedish.out)"; fi

    (
      . ./va.sh
      UI_KEYMAPS=$PWD/menu
      ui_screen() { :; }
      ui_widget_height() { echo 8; }
      ui_gum_pad() { echo 0; }
      gum() {
        if [ "$1" = choose ]; then echo Swedish >> choices; echo Swedish
        else echo confirm >> choices; [ "$(grep -c '^confirm$' choices)" -eq 2 ]; fi
      }
      loadkeys() { return 1; }
      ask_keymap
    ) > /dev/null
    if [ "$(grep -c '^Swedish$' choices)" -eq 2 ] && [ "$(grep -c '^confirm$' choices)" -eq 2 ]; then
      ok "failed loadkeys retries after a declined confirmation"
    else failed "failed loadkeys did not repeat the choice and confirmation"; fi

    (
      . ./va.sh
      work=$PWD/render hostdir=$PWD/render/hosts/test
      mkdir -p "$hostdir"
      cp ${../installer/template/host/configuration.nix} "$hostdir/configuration.nix"
      chmod u+w "$hostdir/configuration.nix"
      export NIX_STATE_DIR=$PWD/nix-state NIX_LOG_DIR=$PWD/nix-log
      hostname=test username=user device=/dev/test disk_mode=whole timezone=UTC
      keymap=de-latin1 xkb_layout=de xkb_variant= encrypt=false recovery_hash=
      substitute_host_files
      # && and not separate lines: this subshell is left of &&, so set -e does not apply in it.
      nix-instantiate --parse "$hostdir/configuration.nix" > /dev/null &&
        grep -qF 'layout = "de";' "$hostdir/configuration.nix" &&
        grep -qF 'variant = "";' "$hostdir/configuration.nix"
    ) && ok "template writes the selected XKB layout and variant" || failed "template lost an XKB substitution"

    password_case() { # label, moved, dead, first answer, accepted answer, refusal count
      local label=$1 moved=$2 dead=$3 first=$4 accepted=$5 refusals=$6
      printf '%s\n' "$first" "$first" > pw-input
      if [ "$refusals" -ne 0 ]; then printf '%s\n' "$accepted" "$accepted" >> pw-input; fi
      rm -f gum-argv mk-argv mk-stdin
      (
        . ./pw.sh
        keymap_moved=$moved keymap_dead=$dead
        printf '0\n' > gum-count
        gum() {
          printf '%s\n' "$*" >> gum-argv
          gum_n=$(cat gum-count)
          gum_n=$((gum_n + 1))
          printf '%s\n' "$gum_n" > gum-count
          # Past the fixture's answers, a fixed one: an unexpected refusal must fail the case, not loop.
          answer=$(sed -n "''${gum_n}p" pw-input)
          printf '%s\n' "''${answer:-zz}"
        }
        ui_gum_pad() { echo 0; }
        ui_left() { printf '%s\n' "$*"; }
        mkpasswd() { printf '%s\n' "$*" >> mk-argv; cat > mk-stdin; echo HASHED; }
        ask_password
        [ "$password_hash" = HASHED ] && [ "$luks_passphrase" = "$accepted" ]
      ) > pw.out 2>&1 || { failed "$label did not accept the safe password"; return; }
      if [ "$(grep -c 'types differently' pw.out || true)" -eq "$refusals" ] &&
        [ "$(wc -l < gum-argv)" -eq $(((refusals + 1) * 2)) ] &&
        [ "$(wc -l < mk-argv)" -eq 1 ] &&
        [ "$(cat mk-stdin)" = "$accepted" ] &&
        ! grep -qF "$first" gum-argv && ! grep -qF "$first" mk-argv &&
        ! grep -qF "$accepted" gum-argv && ! grep -qF "$accepted" mk-argv &&
        ! grep -qF 'types differently' gum-argv mk-argv; then
        ok "$label password handling and argv"
      else failed "$label password handling or argv"; fi
    }
    norwegian=$(grep -F $'\tno-latin1\t' ${../installer/brand/keymaps.txt} | cut -f4)
    latvian=$(grep -F $'\tlv\t' ${../installer/brand/keymaps.txt} | cut -f5)
    icelandic=$(grep -F $'\tis-latin1\t' ${../installer/brand/keymaps.txt} | cut -f4)
    password_case 'Norwegian moved characters' "$norwegian" "" 'a~' ab 1
    password_case 'Latvian dead keys' "" "$latvian" 'á' ab 1
    password_case 'Icelandic multibyte unaffected' "$icelandic" "" 'ä' 'ä' 0
    # ° is C2 B0 and ± is C2 B1: only a byte-wise match refuses this one.
    password_case 'Icelandic shares a byte with a moved character' "$icelandic" "" '±' '±' 0
    password_case 'Icelandic moved character' "$icelandic" "" '°' ab 1
    printable=""
    for ((i = 32; i <= 126; i++)); do
      printf -v octal '\\%03o' "$i"
      printf -v c '%b' "$octal"
      printable+=$c
    done
    password_case 'US printable password' "" "" "$printable" "$printable" 0

    mkdir -p repo-host
    printf '  console.keyMap = "de-latin1";\n' > repo-host/configuration.nix
    (
      . ./pw.sh
      hostdir=$PWD/repo-host
      validate_keymap() { [ "$1" = de-latin1 ]; }
      loadkeys() { printf '%s\n' "$1" >> loaded; }
      ui_left() { printf '%s\n' "$*"; }
      load_repo_keymap
    ) > repo-keymap.out
    if [ "$(cat loaded)" = de-latin1 ] && grep -qF 'disk-prompt layout, de-latin1' repo-keymap.out; then
      ok "repository keymap is loaded and named"
    else failed "repository keymap was not loaded and named"; fi
    rm -f loaded repo-host/configuration.nix
    (
      . ./pw.sh
      hostdir=$PWD/repo-host
      validate_keymap() { return 1; }
      loadkeys() { echo called >> loaded; return 1; }
      ui_left() { printf '%s\n' "$*"; }
      load_repo_keymap
    ) > repo-missing.out
    printf '  console.keyMap = "bad-map";\n' > repo-host/configuration.nix
    (
      . ./pw.sh
      hostdir=$PWD/repo-host
      validate_keymap() { return 1; }
      loadkeys() { echo called >> loaded; }
      ui_left() { printf '%s\n' "$*"; }
      load_repo_keymap
    ) > repo-invalid.out
    printf '  console.keyMap = "de-latin1";\n' > repo-host/configuration.nix
    (
      . ./pw.sh
      hostdir=$PWD/repo-host
      validate_keymap() { :; }
      loadkeys() { return 1; }
      ui_left() { printf '%s\n' "$*"; }
      load_repo_keymap
    ) > repo-load-failed.out
    if [ ! -e loaded ] &&
      grep -qF 'Typing with a US keyboard' repo-missing.out &&
      grep -qF 'Typing with a US keyboard' repo-invalid.out &&
      grep -qF 'Typing with a US keyboard' repo-load-failed.out; then
      ok "missing, invalid and unloadable repository keymaps warn"
    else failed "repository keymap warning or validation"; fi

    # A read that refuses the file must not leave the fetched copy behind.
    rm -f fetched-path
    (
      . ./rs.sh
      curl() { while [ "$1" != -o ]; do shift; done; printf '%s\n' 'password=x' > "$2"; }
      answers_file=https://example.invalid/answers
      resolve_answers > /dev/null
      printf '%s\n' "$answers_fetched" > fetched-path
      exit 2
    ) || true
    p=$(cat fetched-path)
    if [ -n "$p" ] && [ ! -e "$p" ]; then ok "the fetched answers file is removed on exit"; else failed "the fetched answers file survives an exit before main removes it: $p"; fi

    # Static, where behaviour needs a radio or a network.
    grep -q -- '--proto =https --proto-redir =https' rs.sh || failed "curl can follow an https answers URL to plain http"
    [ "$(grep -c 'mkpasswd -m sha-512 -s' ${installScript})" = 4 ] || failed "not every mkpasswd reads its secret from stdin"
    if grep -q 'mkpasswd -m sha-512 "' ${installScript}; then failed "a secret is passed to mkpasswd as an argument"; fi
    sed -n '/^connect_wifi()/,/^}/p' ${installScript} > cw.sh
    grep -q 'nmcli --ask device wifi connect "$ssid"' cw.sh || failed "connect_wifi no longer pipes the password to nmcli --ask"
    if grep -q 'password "$pw"' cw.sh; then failed "connect_wifi puts the Wi-Fi password on nmcli's command line"; fi

    sed -n '/^install_attempts()/,/^}/p' ${installScript} > ia.sh
    sed -n '/^install_once()/,/^}/p' ${installScript} | sed 's@/run/nixarchy-install@./state@g' > io.sh
    sed -n '/^write_password_hash()/,/^}/p' ${installScript} | sed 's@/mnt/var/lib/nixarchy@./hash-target@g' > ph.sh
    grep -q '^install_attempts()' ia.sh || failed "install_attempts is missing"
    grep -q '^install_once()' io.sh || failed "install_once is missing"
    grep -q '^write_password_hash()' ph.sh || failed "write_password_hash is missing"

    if (
      . ./ia.sh
      . ./io.sh
      log=install.log; : > "$log"
      ui_dashboard_start() { :; }
      ui_dashboard_stop() { :; }
      ui_failed() { return 3; }
      sleep() { :; }
      format_disk() { echo format >> phases; }
      run_install() { echo install >> phases; }
      # chown_flake_dir is the post-install phase that can fail: the other two
      # always return 0. It fails once, as a person retrying would see it.
      chown_flake_dir() { echo chown >> phases; [ "$(grep -c '^chown$' phases)" -eq 2 ]; }
      carry_network_profiles() { echo profiles >> phases; }
      take_factory_snapshot() { echo snapshot >> phases; }
      for phase in verify_subvolume_mounts generate_hardware_config install_flake_dir write_password_hash write_hostname; do
        eval "$phase() { :; }"
      done
      install_attempts
    ) > retry.out 2>&1; then retry_rc=0; else retry_rc=$?; fi
    if [ "$retry_rc" -eq 0 ] && [ "$(grep -c '^format$' phases)" -eq 1 ] &&
      [ "$(grep -c '^install$' phases)" -eq 1 ] && [ "$(grep -c '^chown$' phases)" -eq 2 ] &&
      [ "$(grep -c '^snapshot$' phases)" -eq 1 ]; then
      ok "a retry after a successful install repeats only the post-install phases"
    else
      failed "a retry after a successful install reran: $(tr '\n' ' ' < phases) $(cat retry.out)"
    fi

    # The image's phases: no password, no owner, no Wi-Fi keys, no baseline;
    # the machine-id sealed after the install.
    if (
      . ./ia.sh
      . ./io.sh
      log=image.log; : > "$log"
      image=true
      ui_dashboard_start() { :; }
      ui_dashboard_stop() { :; }
      ui_failed() { return 1; }
      sleep() { :; }
      for phase in format_disk verify_subvolume_mounts generate_hardware_config install_flake_dir write_password_hash write_hostname run_install seal_image chown_flake_dir carry_network_profiles take_factory_snapshot; do
        eval "$phase() { echo $phase >> image-phases; }"
      done
      install_attempts
    ) > image-run.out 2>&1 && grep -qx run_install image-phases && grep -qx seal_image image-phases &&
      ! grep -qxE 'write_password_hash|chown_flake_dir|carry_network_profiles|take_factory_snapshot' image-phases; then
      ok "image=yes skips the password, owner, Wi-Fi and baseline phases, and seals the machine-id"
    else failed "image=yes ran: $(tr '\n' ' ' < image-phases) $(cat image-run.out)"; fi

    if (
      . ./ph.sh
      mkdir -p hash-target/password.hash
      chmod() { :; }
      chown() { :; }
      password_hash='$6$test$hash' recovery_hash=
      write_password_hash
    ) > hash-write.out 2>&1; then failed "an unwritable password hash target reported success"
    else ok "an unwritable password hash target fails with no recovery hash"; fi

    [ "$fails" = 0 ] || { echo "$fails case(s) failed (#1079)" >&2; exit 1; }
    touch $out
  ''
