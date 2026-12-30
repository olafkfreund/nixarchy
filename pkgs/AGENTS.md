# pkgs/

The Omarchy tree as a derivation, the commands this repository writes itself,
and the packages nixpkgs does not carry. Histories and measurements:
`docs/internals/pkgs/patching.md` and `docs/internals/pkgs/lessons.md`.
Before changing a patch, read its section there.

## Intent

Omarchy's source is packaged, not reimplemented. `OMARCHY_PATH` points at it in
the store; only the distro-coupled scripts (the ones that run `pacman`) are
replaced or shimmed, so tracking a release is a source bump.
`docs/internals/pkgs/lessons.md#intent`

| path | what it is |
|---|---|
| `omarchy/` | the vendored tree, its patches, and `nix-bin/` |
| `omarchy/nix-bin/` | commands that replace an Arch-coupled upstream one |
| `omarchy/skills/` | what an agent on a nixarchy machine reads |
| `apps/` | packages with no nixpkgs equivalent |
| `doctor.sh`, `verify.sh`, `review.sh` | scripts spliced into derivations |
| `explain.sh` | reads a Nix failure and says what it is |
| `box.nix`, `microvm.nix` | the container and guest runners |
| `rebuild-panel/` | the one Quickshell panel whose source is here: it shares a contract with `nixarchy-apply` (#765); take a flake input otherwise |

## Shell and Nix traps

- **`writeShellApplication` prepends `runtimeInputs` to the caller's PATH.**
  Add every command a script runs, `jq` for JSON included; an undeclared one
  fails only on someone else's machine.
  `docs/internals/pkgs/lessons.md#the-trap-that-has-cost-the-most-here`
- **It also sets `errexit`.** A deliberately failing command says so at the
  call site (`|| status=$?`); exercise the packaged binary, not the file.
  `docs/internals/pkgs/lessons.md#writeshellapplication-also-sets-errexit`
- **Its bash has no `compgen`**, and an `if` hides that (#762).
  `docs/internals/pkgs/lessons.md#writeshellapplications-bash-has-no-compgen-and-an-if-hides-that`
- **`installPhase` is one indented string.** More than a line or two of code
  goes in its own file (#764); count banner columns in characters; `bash -n`
  does not prove a `--replace-fail`'s quoting (#1793).
  `docs/internals/pkgs/lessons.md#a-long-build-phase-is-one-indented-string-and-it-strips-one-indent`
- **The phase has a byte budget** (`checks.install-phase-budget`, #997): long
  explanation goes to `docs/internals/pkgs/` with a `# Why:` pointer.
  `docs/internals/pkgs/lessons.md#why-the-install-phase-says-so-little`
- **Shell moved out of a Nix string** keeps its quoting, not its interpolation
  (#1760). `docs/internals/pkgs/lessons.md#shell-moved-out-of-a-nix-string-keeps-its-quoting-not-its-interpolation-1760`
- **Copy the vendored tree wholesale**, not by allowlist.
  `docs/internals/pkgs/lessons.md#keep-the-vendored-omarchy-tree-together`

## Patch rules

- Patch with `--replace-fail` (patch files: `--fuzz=0`), so a bump fails the
  build. Only `SKILL.md` and `contributing.md` are replaced outright.
- `--replace-fail` can match text an earlier replacement in the same call
  inserted: anchor on upstream-only context (#1823).
- **A new or changed patch needs its `data/bin-ledger.nix` row in the same
  change** (`checks.bin-ledger`).
  `docs/internals/pkgs/patching.md#a-patch-needs-its-ledger-row-in-the-same-change`
- A skill code block never holds `pacman`, `yay`, `/usr/share/omarchy` or Arch
  debuginfod.
- A carried patch says when to drop it. An upstream behaviour fix belongs
  upstream (root §11).
- Every name in `install/*.packages` has a row in `data/omarchy-packages.nix`
  (#1572).
- Before dispatching a changed Omarchy pin, run the `/usr` scan in
  `tests/session.nix` over the packaged bins.
  `docs/internals/pkgs/patching.md#check-command-paths-before-queueing-edge`
- **Nothing may sed `/etc/pam.d`**: `sed -i` detaches the file from NixOS.
  `docs/internals/pkgs/patching.md#nothing-may-sed-etcpamd`

## Sections by topic

Read the one you touch. All are in `docs/internals/pkgs/patching.md` (anchor
shown) unless a full path is given.

| topic | anchor |
|---|---|
| how patching upstream works | `#patching-upstream` |
| Hyprforge's and `layouts.lua`'s hooks (#1059, #1596) | `#hyprforge-s-hook-lives-in-the-store-hyprland-lua`, `#layouts-load-point` |
| restart-shell (#953, #982), finding the running shell (#963) | `#omarchy-restart-shell-waits-for-the-old-shell-to-be-gone-953`, `#the-tree-a-restarted-shell-runs-982`, `#the-first-patch-to-omarchy-shell-963`, `#omarchy-shell-finds-its-instance-by-config-path-which-moves-here` |
| the menu: close, bugs, width, pacman, sync load | `#omarchy-menu-close-never-starts-dictation-1070`, `#the-menus-own-bugs-1305`, `#the-menu-fits-its-widest-label-1339`, `#the-menu-asks-pacman-and-ignores-disabled-1301`, `#nixarchy-menu-loads-synchronously-1313` |
| keybindings menu | `#the-keybindings-menu-drops-undescribed-submap-binds` |
| browsers and web apps | `#launch-browser-refuses-to-launch-itself-1342`, `#every-web-app-failed-with`, `#the-web-app-keybinding-upstream-breaks-and-the-one-word-fix`, `#chromium-browserdesktop-is-renamed-on-three-more-paths-that-name-it` |
| Chromium, Chrome, 1Password | `#chromium-reads-its-flags-through-our-launcher-1491`, `#chrome-s-policy-on-edge-1764`, `#onepassword-extension-dir`, `#the-browser-theme-policy-and-why-402-broke-it` |
| themes and backgrounds | `#theme-set-copies-from-the-store-writable`, `#the-stock-themes-stills-are-their-own-package`, `#osaka-jade-is-bundled-again-1698`, `#zed-theme-setter-has-no-upstream-equivalent`, `#wallpapers-are-capped-at-4096px-so-they-can-become-a-texture`, `#video-and-gif-desktop-backgrounds-backported-onto-v404-1153` |
| text size, shell rc files, version channel | `#display-text-size-on-a-managed-config-948`, `#shell-rc-files-name-their-own-omarchy-path`, `#version-channel-reads-nixos-version` |
| greeter and boot splash | `#the-sddm-greeter-theme-and-why-it-is-not-omarchy-refresh-sddms-copy`, `#sddm-lastuser-is-seeded-in-main-qml`, `#the-greeter-follows-the-omarchy-theme-1927`, `#the-boot-splash-wears-the-nixarchy-wordmark`, `#boot-splash-animation-is-played-at-build-time`, `#the-rest-of-the-lock-screen-theme-track-bar-passphrase-field-and-dots` |
| shell plugins, panels, `shell.json` | `#a-keep-loaded-plugin-lost-its-shell-api-the-first-time-shelljson-changed`, `#omarchy-plugin-remove-rebuilt-every-plugin-twice-and-took-the-bar-with-it`, `#a-layout-only-shelljson-save-rebuilt-every-plugin-and-froze-the-bar`, `#panel-loaders-survive-a-plugin-change-1155`, `#the-watcher-reaper-checks-the-scan-1923`, `#refresh_shell_config-has-no-rescanplugins-fallback-901`, `#shell-panel-open-verbs-are-carried` |
| notifications | `#a-notification-its-sender-closed-never-left-the-screen`, `#notification-history-keeps-text-for-the-newest-rows-1663` |
| agents and their skills | `#the-agent-skills-upstream-writes-for-arch`, `#default-agent-menu-commands-use-the-id`, `#omarchy-agent-gets-antigravity`, `#typed-agents-go-through-a-nix-dispatch-directory` |
| user-file migrations (read before a bump) | `#user-file-migrations-1610` |
| first-run, lock, power, audio, Fcitx5 | `#first-run-must-not-enable-nixos-user-units`, `#omarchy-apply-lock-resets-path-to-nothing`, `#power-actions-authorise-before-closing-windows-1659`, `#speaker-tuning-execstart`, `#fcitx5-packaged-png-glyphs-1688` |
| script patches across three pins (#1896) | `#quattro-script-ports` |
| package ledger, Aether's lockfile | `#the-package-ledger-is-the-decision-record-1572`, `#aethers-lockfile` |
| nix-update carry (#1851) | `#nix-update-is-patched-for-the-updaters-only-1851` |
| Rust system libraries (#1722) | `docs/internals/pkgs/lessons.md#cargo-system-libs-1722` |
| rebuilding from a branch (#1037) | `docs/internals/pkgs/lessons.md#a-rebuild-built-whatever-branch-the-checkout-was-on` |

## Tests

| check | covers |
|---|---|
| `omarchy` | the tree builds, and the README's counts still match it |
| `omarchy-runtime` | the replaced commands run |
| `patched-files` | every `--replace-fail` patch still applies |
| `etc-overlay` | upstream's `/etc` files are each classified in `data/etc-overlay.nix` |
| `offline-voice` | Omarchy's own code speaks a sentence and both recognisers write it down, with no network; it compiles two libraries and downloads 545 MB of models (#2468) |
| `dictation-choice` | choosing or removing an engine selects it only after every step worked (#2468) |
| `doctor-graphics` | the doctor's GPU rules, against fixture machines |
| `doctor-ldd` | the doctor's dynamic-link check, against binaries built broken |
| `dashboard-clock` | the install dashboard against a rewound clock |
| `explain` | the error explainer, against errors produced inside the check |
