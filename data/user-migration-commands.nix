# Every omarchy-* command named by an Omarchy migration that is not already a direct
# user-file hit has a row here; `checks.user-migrations-ledger` (tests/user-migrations-ledger.nix)
# follows one level of calls when `follow = true`, and `edge` ("only" | "absent") says when a row
# is needed on one pin only. See docs/internals/pkgs/patching.md#user-file-migrations-1610.
{
  "omarchy-agent-skills-link" = {
    follow = true;
    reason = "links each skill Omarchy ships into the agent harnesses' skill directories under ~/.agents, ~/.claude, ~/.pi, ~/.gemini and ~/.hermes, and removes links to skills the tree no longer has";
  };
  "omarchy-agent-pi-defaults" = {
    follow = true;
    reason = "links Omarchy's Pi extensions folder to ~/.pi/agent/extensions/omarchy, replacing a link into another Omarchy tree and leaving a folder or link of the user's own, and writes collapseChangelog into ~/.pi/agent/settings.json only where the user has not chosen";
  };
  "omarchy-install-chromium-system-title-bar" = {
    follow = true;
    reason = "writes the system title bar choice into Chromium-family Preferences under ~/.config, for profiles that never chose (#1985)";
  };
  "omarchy-models-launchers" = {
    follow = true;
    reason = "omarchy-agent-local-launchers, renamed in quattro ebd2974: writes one .desktop file and a vendor-logo SVG icon under ~/.local/share for each local model that is set up, and removes those of models taken away";
  };
  "omarchy-voice" = {
    edge = "only";
    follow = false;
    reason = "named as a pacman package by 1798510142, not run: the migration only asks whether it is installed (#2281)";
  };
  "omarchy-audio-tuning" = {
    follow = true;
    reason = "writes ~/.config/pipewire/omarchy-speaker-tuning.conf and ~/.config/systemd/user/omarchy-speaker-tuning.service";
  };
  "omarchy-camera-tuning" = {
    follow = true;
    reason = "writes the camera tuning's user config and enables and restarts its user units, as omarchy-audio-tuning does for the speakers";
  };
  "omarchy-bar" = {
    follow = true;
    reason = "updates bar layout and widget settings in ~/.config/omarchy/shell.json via omarchy-shell-config and omarchy-shell IPC";
  };
  "omarchy-apply-high-memory" = {
    edge = "only";
    follow = false;
    reason = "writes app-graphical.slice's memory caps under /run/systemd/user as root, and writes no user files (#2281)";
  };
  "omarchy-cmd-default-browser" = {
    follow = false;
    reason = "reads the browser MIME defaults and writes no user files";
  };
  "omarchy-cmd-editor-mimetypes" = {
    follow = true;
    reason = "rewrites ~/.config/mimeapps.list and copies omarchy-launch-editor.desktop into ~/.local/share/applications";
  };
  "omarchy-done" = {
    follow = true;
    reason = "checks or touches a setup marker under ~/.local/state/omarchy/done/";
  };
  "omarchy-hook-install" = {
    follow = true;
    reason = "copies a hook script into ~/.config/omarchy/hooks/<type>.d/";
  };
  "omarchy-hyprland-monitor-config-upgrade" = {
    follow = true;
    reason = "rewrites ~/.config/hypr/monitors.lua to the new template and saves a .bak.<time> backup";
  };
  "omarchy-install-browser-extensions" = {
    follow = true;
    reason = "repairs --load-extension in ~/.config/<browser>-flags.conf and the native-messaging hosts under ~/.config/<profile>";
  };
  "omarchy-install-chromium-copy-url" = {
    follow = true;
    reason = "writes NativeMessagingHosts/org.omarchy.copy_url.json into browser dirs under ~/.config";
  };
  "omarchy-install-chromium-ytdlp" = {
    follow = true;
    reason = "writes NativeMessagingHosts/org.omarchy.ytdlp.json into browser dirs under ~/.config";
  };
  "omarchy-install-video-decode" = {
    follow = true;
    reason = "writes ~/.config/mpv/mpv.conf and ~/.config/chromium-flags.conf (plus ~/.config/chrome-flags.conf on edge)";
  };
  "omarchy-migrate" = {
    follow = false;
    reason = "records markers in ~/.local/state/omarchy/migrations and runs migrations, which are triaged themselves";
  };
  "omarchy-mise-default-tools" = {
    follow = true;
    reason = "writes or removes ~/.config/mise/miserc.toml on disable/enable";
  };
  "omarchy-powerprofiles-set" = {
    follow = false;
    reason = "writes only Omarchy's own state under ~/.local/state/omarchy/powerprofiles";
  };
  "omarchy-provision-next-boot" = {
    follow = true;
    reason = "queues and runs Omarchy commands for the next login under ~/.local/state/omarchy/next-boot (#1985)";
  };
  "omarchy-refresh-applications" = {
    follow = true;
    reason = "copies .desktop launchers into ~/.local/share/applications/";
  };
  "omarchy-install-ai-cli" = {
    follow = false;
    reason = "migrations only call it with --check, which looks for the CLI on PATH and writes nothing; installing goes through the agent packages (#2070)";
  };
  "omarchy-install-ai-cli-agy" = {
    follow = true;
    reason = "writes altScreenMode into ~/.gemini/antigravity-cli/settings.json where the user has not chosen, through a link if the file is one (#2070)";
  };
  "omarchy-security-ssh-agent" = {
    edge = "only";
    follow = true;
    reason = "quattro d10a208's TPM SSH agent: writes ~/.config/environment.d/95-ssh-tpm-agent.conf and a drop-in under ~/.config/systemd/user/ssh-tpm-agent.service.d, and can remove gcr's environment.d file and disable its socket. Migration 1796630073 runs it only after /etc/udev/rules.d/71-omarchy-tpm-uaccess.rules exists, and exits 75 to wait until then";
  };
  "omarchy-state" = {
    follow = false;
    reason = "writes and removes only state markers in ~/.local/state/omarchy";
  };
  "omarchy-theme-set-icons" = {
    edge = "only"; # not needed from quattro f327c2d on (#2432)
    follow = true;
    reason = "renders the selected icon set into user state and links it into the hicolor applications directory (#1985)";
  };
  "omarchy-theme-refresh" = {
    follow = true;
    reason = "runs omarchy-theme-set for the active theme, which rewrites themed user configs in ~/.config and ~/.local/share";
  };
  "omarchy-theme-set-browser" = {
    edge = "only"; # not needed from quattro f327c2d on (#2432)
    follow = false;
    reason = "reads ~/.local/state/omarchy/current/theme and writes only system policy files under /etc via omarchy-theme-set-browser-policy";
  };
  "omarchy-theme-set-fcitx5" = {
    follow = true;
    reason = "writes ~/.local/share/fcitx5/themes/omarchy/theme.conf and edits ~/.config/fcitx5/conf/classicui.conf on --activate";
  };
  "omarchy-theme-set-hermes" = {
    follow = true;
    reason = "writes ~/.hermes/skins/omarchy.yaml and updates ~/.hermes/config.yaml via hermes config set";
  };
  "omarchy-theme-set-keyboard-razer" = {
    follow = false;
    reason = "reads the theme's keyboard color and writes Razer sysfs files only, no user files (#1985)";
  };
  "omarchy-update-keyring" = {
    follow = false;
    reason = "GNUPGHOME is a temporary mktemp directory used to refresh /etc/pacman.d/gnupg";
  };
}
