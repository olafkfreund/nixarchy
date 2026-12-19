# Why each visible menu row that reaches a hazard is acceptable or pending (#1304).
# Read by checks.menu-actions (tests/menu-actions.nix); the walk is described in
# .github/scripts/check-menu-actions.py. A `hidden:` row must have when = false;
# any other reason must still reach a hazard, or the entry is stale. `pending`
# is temporary: Part 4 of the series forbids it.
{ lib, omarchy }:
{
  "agent.make.app" = {
    reason = "unreached: omarchy-agent-make starts the default agent through omarchy-agent, which calls omarchy-agent-local only for status and overlay, never share (the branch that sets up sshd); the OpenClaw user unit starts only when OpenClaw is the default agent, as for the agent.harness rows";
    edge = "only";
  };
  "agent.make.game" = {
    reason = "unreached: omarchy-agent-make starts the default agent through omarchy-agent, which calls omarchy-agent-local only for status and overlay, never share (the branch that sets up sshd); the OpenClaw user unit starts only when OpenClaw is the default agent, as for the agent.harness rows";
    edge = "only";
  };
  "setup.git" = {
    reason = "session: restarts the user's XCompose unit after writing the git identity into ~/.XCompose (quattro 2eb7eb3 moved the row from setup.config.git)";
    edge = "only";
  };
  "agent.make.plugin" = {
    reason = "unreached: omarchy-agent-make starts the default agent through omarchy-agent, which calls omarchy-agent-local only for status and overlay, never share (the branch that sets up sshd); the OpenClaw user unit starts only when OpenClaw is the default agent, as for the agent.harness rows";
    edge = "only";
  };
  "agent.make.theme" = {
    reason = "unreached: omarchy-agent-make starts the default agent through omarchy-agent, which calls omarchy-agent-local only for status and overlay, never share (the branch that sets up sshd); the OpenClaw user unit starts only when OpenClaw is the default agent, as for the agent.harness rows";
    edge = "only";
  };
  "appearance.voice-effect.halo" = {
    reason = "unreached: omarchy-voice effect writes ~/.config/omarchy/voice.json and messages the shell; omarchy-voice calls omarchy-models only from its setup subcommand, and the voice package never calls share (the branch that sets up sshd)";
    edge = "only";
  };
  "appearance.voice-effect.ribbons" = {
    reason = "unreached: omarchy-voice effect writes ~/.config/omarchy/voice.json and messages the shell; omarchy-voice calls omarchy-models only from its setup subcommand, and the voice package never calls share (the branch that sets up sshd)";
    edge = "only";
  };
  "setup.default.voice-brain" = {
    reason = "session: omarchy-voice brain --menu saves the brain choice in ~/.config/omarchy/voice.json and an API key with secret-tool; a local brain may start an already set-up model's user unit through omarchy-models, and the voice package never calls share (the branch that sets up sshd)";
    edge = "only";
  };
  "setup.default.voice.install" = {
    reason = "session: omarchy-voice language --install runs omarchy-voice setup, which runs omarchy-models use best voice: the model lands in the user's home and its user unit starts, after the same Podman preflight as any omarchy-models use (programs.nixarchy.services.agent-local); it never calls share (the branch that sets up sshd)";
    edge = "only";
  };
  "setup.default.voice.man" = {
    reason = "session: omarchy-voice voice saves the choice and plays a preview, which may start an already set-up voice model's user unit through omarchy-models start and hold; the built-in preview never calls share (the branch that sets up sshd), and a same-named executable in the user's own voice plugin directory runs the user's code instead";
    edge = "only";
  };
  "setup.default.voice.woman" = {
    reason = "session: omarchy-voice voice saves the choice and plays a preview, which may start an already set-up voice model's user unit through omarchy-models start and hold; the built-in preview never calls share (the branch that sets up sshd), and a same-named executable in the user's own voice plugin directory runs the user's code instead";
    edge = "only";
  };
  "install.browser.chromium" = {
    reason = "unreached: the row is disabled while omarchy-pkg-present chromium holds, and Chromium is a runtime dependency of the package (chromium-flags in pkgs/omarchy/default.nix), so the pacman path in omarchy-install-browser never runs";
    edge = "only";
  };
  "agent.harness.agy" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it The agents panel's tailnet sharing (omarchy-agent-local share) sets up sshd; omarchy-agent calls omarchy-agent-local only for status and overlay, so this row never takes that branch.";
    edge = "only";
  };
  "agent.harness.amp" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it The agents panel's tailnet sharing (omarchy-agent-local share) sets up sshd; omarchy-agent calls omarchy-agent-local only for status and overlay, so this row never takes that branch.";
    edge = "only";
  };
  "agent.harness.claude" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it The agents panel's tailnet sharing (omarchy-agent-local share) sets up sshd; omarchy-agent calls omarchy-agent-local only for status and overlay, so this row never takes that branch.";
    edge = "only";
  };
  "agent.harness.codex" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it The agents panel's tailnet sharing (omarchy-agent-local share) sets up sshd; omarchy-agent calls omarchy-agent-local only for status and overlay, so this row never takes that branch.";
    edge = "only";
  };
  "agent.harness.commandcode" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it The agents panel's tailnet sharing (omarchy-agent-local share) sets up sshd; omarchy-agent calls omarchy-agent-local only for status and overlay, so this row never takes that branch.";
    edge = "only";
  };
  "agent.harness.copilot" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it The agents panel's tailnet sharing (omarchy-agent-local share) sets up sshd; omarchy-agent calls omarchy-agent-local only for status and overlay, so this row never takes that branch.";
    edge = "only";
  };
  "agent.harness.crush" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it The agents panel's tailnet sharing (omarchy-agent-local share) sets up sshd; omarchy-agent calls omarchy-agent-local only for status and overlay, so this row never takes that branch.";
    edge = "only";
  };
  "agent.harness.cursor-agent" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it The agents panel's tailnet sharing (omarchy-agent-local share) sets up sshd; omarchy-agent calls omarchy-agent-local only for status and overlay, so this row never takes that branch.";
    edge = "only";
  };
  "agent.harness.devin" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it The agents panel's tailnet sharing (omarchy-agent-local share) sets up sshd; omarchy-agent calls omarchy-agent-local only for status and overlay, so this row never takes that branch.";
    edge = "only";
  };
  "agent.harness.dsh" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it The agents panel's tailnet sharing (omarchy-agent-local share) sets up sshd; omarchy-agent calls omarchy-agent-local only for status and overlay, so this row never takes that branch.";
    edge = "only";
  };
  "agent.harness.freebuff" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it The agents panel's tailnet sharing (omarchy-agent-local share) sets up sshd; omarchy-agent calls omarchy-agent-local only for status and overlay, so this row never takes that branch.";
    edge = "only";
  };
  "agent.harness.grok" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it The agents panel's tailnet sharing (omarchy-agent-local share) sets up sshd; omarchy-agent calls omarchy-agent-local only for status and overlay, so this row never takes that branch.";
    edge = "only";
  };
  "agent.harness.hermes" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it The agents panel's tailnet sharing (omarchy-agent-local share) sets up sshd; omarchy-agent calls omarchy-agent-local only for status and overlay, so this row never takes that branch.";
    edge = "only";
  };
  "agent.harness.kilo" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it The agents panel's tailnet sharing (omarchy-agent-local share) sets up sshd; omarchy-agent calls omarchy-agent-local only for status and overlay, so this row never takes that branch.";
    edge = "only";
  };
  "agent.harness.kimi" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it The agents panel's tailnet sharing (omarchy-agent-local share) sets up sshd; omarchy-agent calls omarchy-agent-local only for status and overlay, so this row never takes that branch.";
    edge = "only";
  };
  "agent.harness.kiro-cli" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it The agents panel's tailnet sharing (omarchy-agent-local share) sets up sshd; omarchy-agent calls omarchy-agent-local only for status and overlay, so this row never takes that branch.";
    edge = "only";
  };
  "agent.harness.mcode" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it The agents panel's tailnet sharing (omarchy-agent-local share) sets up sshd; omarchy-agent calls omarchy-agent-local only for status and overlay, so this row never takes that branch.";
    edge = "only";
  };
  "agent.harness.muse" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it The agents panel's tailnet sharing (omarchy-agent-local share) sets up sshd; omarchy-agent calls omarchy-agent-local only for status and overlay, so this row never takes that branch.";
    edge = "only";
  };
  "agent.harness.omp" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it The agents panel's tailnet sharing (omarchy-agent-local share) sets up sshd; omarchy-agent calls omarchy-agent-local only for status and overlay, so this row never takes that branch.";
    edge = "only";
  };
  "agent.harness.openclaw" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it The agents panel's tailnet sharing (omarchy-agent-local share) sets up sshd; omarchy-agent calls omarchy-agent-local only for status and overlay, so this row never takes that branch.";
    edge = "only";
  };
  "agent.harness.opencode" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it The agents panel's tailnet sharing (omarchy-agent-local share) sets up sshd; omarchy-agent calls omarchy-agent-local only for status and overlay, so this row never takes that branch.";
    edge = "only";
  };
  "agent.harness.ori" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it The agents panel's tailnet sharing (omarchy-agent-local share) sets up sshd; omarchy-agent calls omarchy-agent-local only for status and overlay, so this row never takes that branch.";
    edge = "only";
  };
  "agent.harness.pi" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it The agents panel's tailnet sharing (omarchy-agent-local share) sets up sshd; omarchy-agent calls omarchy-agent-local only for status and overlay, so this row never takes that branch.";
    edge = "only";
  };
  "agent.harness.qwen" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it The agents panel's tailnet sharing (omarchy-agent-local share) sets up sshd; omarchy-agent calls omarchy-agent-local only for status and overlay, so this row never takes that branch.";
    edge = "only";
  };
  "install.ai.herdr" = {
    reason = "unreached: its theme refresh reaches theme-set-hermes, which runs omarchy-install-hermes-cli --check only; its user-unit stop is the --now branch";
    edge = "only";
  };
  "install.ai.desktop.herdr" = {
    reason = "session: the desktop install path can stop the user's Hermes unit before replacing it; its theme refresh can run a remote command only for a linked Herdr machine.";
    edge = "only";
  };
  # quattro 8c31a0d: removing the current theme then sets one (#2281). The file is
  # the one this range adds (7412676), so it marks a pin with that change.
  "remove.theme" = {
    reason = "session: after deleting the theme's folder, removing the current theme runs omarchy-theme-set (the bundled theme of that name, else tokyo-night), which restarts the user's session units; its theme refresh runs a remote command only with Herdr theme sync on and an enabled Herdr machine.";
    upstreamFile = "install/hardware/qualcomm/sleep-wakeups.sh";
  };
  "install.preinstalls" =
    "owned: adds missing launchers only, never overwrites; its one rm is its own marker (decision 2, checks.remove-preinstalls)";
  "install.style.font.bitstream" = "session: restarts the user's shell unit";
  "install.style.font.cascadia" = "session: restarts the user's shell unit";
  "install.style.font.fira" = "session: restarts the user's shell unit";
  "install.style.font.iosevka" = "session: restarts the user's shell unit";
  "install.style.font.meslo" = "session: restarts the user's shell unit";
  "install.style.font.victor" = "session: restarts the user's shell unit";
  "install.style.theme" =
    "unreached: theme-set-hermes runs omarchy-install-hermes-cli --check only; its user-unit stop is the --now branch";
  "learn.keybindings" = {
    reason = "unreached: omarchy-menu-keybindings runs omarchy-language with no argument, which only prints the language; its shell restart is the set branch";
    edge = "absent";
  };
  "remove.development.elixir.phoenix" = "hidden: there is nothing to remove (#1625)";
  "remove.phone" = {
    reason = "inert: omarchy-pkg-drop's pacman -Qq answers nothing here, so it drops nothing; the script otherwise stops adb's server and removes only the three launcher entries omarchy-install-phone wrote, each marked X-Omarchy-Phone=true (#2281)";
    upstreamFile = "bin/omarchy-remove-phone";
  };
  "remove.security.fido2" = "guidance: exits 1 before its writers (decision 7, checks.menu-guidance)";
  "remove.security.sudoless-docker" =
    "guidance: exits 1 before its writers (decision 6, checks.menu-guidance)";
  "remove.service.ssh-agent" = {
    reason = "session: disables the user's gcr-ssh-agent socket and removes its own environment.d file";
    edge = "only"; # the tag only: quattro d10a208 replaced it with setup.security.ssh.* (#2184)
  };
  "setup.config.git" = {
    reason = "session: restarts the user's XCompose unit after writing the git identity into ~/.XCompose";
    edge = "absent";
  };
  "setup.config.xcompose" = "session: restarts the user's XCompose unit";
  "setup.default.agent.agy" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it";
    edge = "absent";
  };
  "setup.default.agent.amp" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it";
    edge = "absent";
  };
  "setup.default.agent.claude" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it";
    edge = "absent";
  };
  "setup.default.agent.codex" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it";
    edge = "absent";
  };
  "setup.default.agent.commandcode" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it";
    edge = "absent";
  };
  "setup.default.agent.copilot" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it";
    edge = "absent";
  };
  "setup.default.agent.crush" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it";
    edge = "absent";
  };
  "setup.default.agent.cursor-agent" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it";
    edge = "absent";
  };
  "setup.default.agent.devin" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it";
    edge = "absent";
  };
  "setup.default.agent.dsh" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it";
    edge = "absent";
  };
  "setup.default.agent.freebuff" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it";
    edge = "absent";
  };
  "setup.default.agent.grok" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it";
    edge = "absent";
  };
  "setup.default.agent.hermes" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it";
    edge = "absent";
  };
  "setup.default.agent.kilo" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it";
    edge = "absent";
  };
  "setup.default.agent.kimi" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it";
    edge = "absent";
  };
  "setup.default.agent.kiro-cli" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it";
    edge = "absent";
  };
  "setup.default.agent.mcode" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it";
    edge = "absent";
  };
  "setup.default.agent.muse" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it";
    edge = "absent";
  };
  "setup.default.agent.omp" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it";
    edge = "absent";
  };
  "setup.default.agent.openclaw" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it";
    edge = "absent";
  };
  "setup.default.agent.opencode" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it";
    edge = "absent";
  };
  "setup.default.agent.ori" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it";
    edge = "absent";
  };
  "setup.default.agent.pi" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it";
    edge = "absent";
  };
  "setup.default.agent.qwen" = {
    reason = "session: the OpenClaw branch starts a user unit; other agents never take it";
    edge = "absent";
  };
  "setup.default.browser.brave" =
    "owned: its one rm clears its own pending-default-browser marker after setting the default (#1623, checks.menu-conditions)";
  "setup.default.browser.brave-origin" =
    "owned: its one rm clears its own pending-default-browser marker after setting the default (#1623, checks.menu-conditions)";
  "setup.default.browser.chrome" =
    "owned: its one rm clears its own pending-default-browser marker after setting the default (#1623, checks.menu-conditions)";
  "setup.default.browser.chromium" =
    "owned: its one rm clears its own pending-default-browser marker after setting the default (#1623, checks.menu-conditions)";
  "setup.default.browser.edge" =
    "owned: its one rm clears its own pending-default-browser marker after setting the default (#1623, checks.menu-conditions)";
  "setup.default.browser.firefox" =
    "owned: its one rm clears its own pending-default-browser marker after setting the default (#1623, checks.menu-conditions)";
  "setup.default.browser.ladybird" = {
    edge = "only";
    reason = "owned: clears only the pending-default-browser marker after a successful XDG default change. When the lowercase command is missing, nixarchy-default-install refuses with guidance because nixpkgs installs Ladybird.";
  };
  "setup.default.browser.zen" =
    "owned: its one rm clears its own pending-default-browser marker after setting the default (#1623, checks.menu-conditions)";
  "setup.default.editor.cursor" =
    "owned: its one rm clears its own pending-default-editor marker after setting the default (#1623, checks.menu-conditions)";
  "setup.default.editor.emacs" =
    "owned: its one rm clears its own pending-default-editor marker after setting the default (#1623, checks.menu-conditions)";
  "setup.default.editor.helix" =
    "owned: its one rm clears its own pending-default-editor marker after setting the default (#1623, checks.menu-conditions)";
  "setup.default.editor.neovim" =
    "owned: its one rm clears its own pending-default-editor marker after setting the default (#1623, checks.menu-conditions)";
  "setup.default.editor.plain" = {
    reason = "owned: its one rm clears its own pending-default-editor marker after setting the default (#1623, checks.menu-conditions)";
    edge = "only";
  };
  "setup.default.editor.sublime" =
    "owned: its one rm clears its own pending-default-editor marker after setting the default (#1623, checks.menu-conditions)";
  "setup.default.editor.vim" =
    "owned: its one rm clears its own pending-default-editor marker after setting the default (#1623, checks.menu-conditions)";
  "setup.default.editor.vscode" =
    "owned: its one rm clears its own pending-default-editor marker after setting the default (#1623, checks.menu-conditions)";
  "setup.default.editor.zed" =
    "owned: its one rm clears its own pending-default-editor marker after setting the default (#1623, checks.menu-conditions)";
  "setup.network.dns.alidns" = {
    reason = "guidance: exits 1 before its writers (decision 4, checks.menu-guidance)";
    edge = "only";
  };
  "setup.network.dns.cloudflare" =
    "guidance: exits 1 before its writers (decision 4, checks.menu-guidance)";
  "setup.network.dns.custom" =
    "guidance: exits 1 before its writers (decision 4, checks.menu-guidance)";
  "setup.network.dns.dhcp" =
    "guidance: exits 1 before its writers (decision 4, checks.menu-guidance)";
  "setup.network.dns.google" =
    "guidance: exits 1 before its writers (decision 4, checks.menu-guidance)";
  "setup.security.fido2" =
    "unreached: names omarchy-remove-security-fido2 in its guidance text and never runs it; where setup and removal are one omarchy-security-fido2 (#2155), the walker reads the --disable branch, which exits 1 before its writers (checks.menu-guidance)";
  "setup.security.fingerprint" = "guidance: exits 1 before omarchy-apply-lock";
  "setup.security.ssh-agent" = {
    reason = "session: enables the user's gcr-ssh-agent socket";
    edge = "only"; # the tag only: quattro d10a208 replaced it with setup.security.ssh.* (#2184)
  };
  "setup.security.ssh.gcr-off" = {
    reason = "session: disables the user's gcr-ssh-agent socket and removes its environment.d file";
    edge = "only";
  };
  "setup.security.sudoless-docker" =
    "guidance: exits 1 before its writers (decision 6, checks.menu-guidance)";
  "trigger.reminder.clear" = "session: creates, shows or clears the user's reminder timer unit";
  "trigger.reminder.set" = "session: creates, shows or clears the user's reminder timer unit";
  "trigger.reminder.show" = "session: creates, shows or clears the user's reminder timer unit";
  "trigger.toggle.crash-capture-on" =
    "session: toggles the user's crash-capture unit. Its crash handler reaches omarchy-models through omarchy-agent, which asks it only for status and overlay, never share (the branch that sets up sshd)";
  "trigger.toggle.crash-capture-off" =
    "session: toggles the user's crash-capture unit. Its crash handler reaches omarchy-models through omarchy-agent, which asks it only for status and overlay, never share (the branch that sets up sshd)";
  "update.config.shell" = "session: restarts the user's shell unit";
  "update.firmware" = {
    reason = "unreached: the /boot install runs only if /usr/lib/fwupd/efi/fwupdx64.efi exists, which it never does here (decision 11)";
    # Shipped with quattro 050b988, which removed the /boot install.
    upstreamMissing = "test/shell.d/update-firmware-test.sh";
  };
  "update.hardware.audio" = "session: restarts the user's audio units";
  "update.hardware.bluetooth" = "runtime: resets bluetooth for this boot; nothing a rebuild owns";
  "update.hardware.trackpad" =
    "runtime: reloads the trackpad driver for this boot; nothing a rebuild owns";
  "update.hardware.wifi" = "runtime: resets wifi for this boot; nothing a rebuild owns";
  "update.password" = {
    reason = "unreached: pacman is omarchy-lifecycle-dispatch reading /var/lib/pacman/local, which x86_64 never reaches (exit 0 first); quattro's Update > Password, which changes the login and disk passwords together (#1896)";
    edge = "only";
  };
  "update.password.drive" = {
    reason = "unreached: pacman is omarchy-lifecycle-dispatch reading /var/lib/pacman/local, which x86_64 never reaches (exit 0 first)";
    edge = "absent";
  };
  "update.process.shell" = "session: restarts the user's shell unit";
  # #21459 put setup and removal in one script, and the walker reads all of it (#2155).
  "remove.security.fingerprint" = {
    reason = "unreached: omarchy-apply-lock and omarchy-lifecycle-dispatch are setup's; the row runs omarchy-security-fingerprint --disable, whose remove_fingerprint() only deletes the invoking account's saved prints (checks.remove-fingerprint)";
    upstreamFile = "bin/omarchy-security-fingerprint";
  };
  "system.logout" = {
    reason = "session: stops the user's session units through omarchy-system-session, as uwsm stop did before quattro's native session (#2258)";
    upstreamFile = "bin/omarchy-system-session";
  };
  "system.suspend" = {
    reason = "unreached: omarchy-system runs omarchy-system-session (a stop of the user's session units) only in its logout branch; this row takes the suspend branch (#2258)";
    upstreamFile = "bin/omarchy-system-session";
  };
  "system.hibernate" = {
    reason = "unreached: omarchy-system runs omarchy-system-session (a stop of the user's session units) only in its logout branch; this row takes the hibernate branch (#2258)";
    upstreamFile = "bin/omarchy-system-session";
  };
  "system.reboot" = {
    reason = "unreached: omarchy-system runs omarchy-system-session (a stop of the user's session units) only in its logout branch; this row takes the reboot branch (#2258)";
    upstreamFile = "bin/omarchy-system-session";
  };
  "system.firmware" = {
    reason = "unreached: omarchy-system runs omarchy-system-session (a stop of the user's session units) only in its logout branch; this row takes the firmware branch (#2258)";
    upstreamFile = "bin/omarchy-system-session";
  };
  "system.shutdown" = {
    reason = "unreached: omarchy-system runs omarchy-system-session (a stop of the user's session units) only in its logout branch; this row takes the shutdown branch (#2258)";
    upstreamFile = "bin/omarchy-system-session";
  };
  "system.lock" = {
    reason = "unreached: omarchy-system-lock reaches omarchy-system, which runs omarchy-system-session only in its logout branch (#2258)";
    upstreamFile = "bin/omarchy-system-session";
  };
}
// lib.optionalAttrs (builtins.pathExists "${omarchy}/bin/omarchy-region-set") {
  "learn.omarchy" =
    "session: opening the manual as a web app can restart the user's shell and reload that desktop session";
  "setup.region.formats" =
    "session: restarts the user's shell to apply their selected regional formats";
}
