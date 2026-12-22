# The fifth catalogue -- and the odd one out among the other four. Every other
# catalogue in this directory describes something (an app, a service, a devenv
# preset) and something else turns the description into Nix. This one *is*
# Nix: `module` names a path this repo evaluates itself, into a NixOS closure,
# because a template has to be buildable for `nix build .#checks...` (the next
# issue, #224) to prove it boots without booting it.
#
# That is also why `module` is a path and not a `lines` string the way
# the devenv templates' `lines` are (they live in nixarchy-devenv now, #802).
# devenv.nix is never evaluated here --
# it is pasted into a file this repo will never see again, so a typo in it is
# invisible until `nixarchy dev init` builds the shell. A microvm template
# left as a string would carry the same blind spot into something we DO
# control, for no reason: nothing stops us from writing it as real Nix and
# having a check build it.
#
# ## The bar: a template is exactly a NixOS module
#
# The same bar the devenv templates set for themselves, translated to this
# catalogue's material. Plain NixOS plus whatever microvm.nix's own options
# add -- no nixarchy vocabulary. The user who outgrows a template copies
# `module` into a flake of their own and grows it from the NixOS manual and
# microvm.nix's options reference, not from a page on this project.
#
# Two rules follow, and both exist to protect the closure rather than taste:
#
#   * Nothing in a template may depend on a per-VM value. flake.nix's
#     `lib.mkMicrovm` builds one runner per template, shared by every VM a
#     user ever names from it -- the name is a directory the runner is
#     `exec`'d inside, never a Nix argument (see modules/microvm/guest.nix for
#     how the guest learns its hostname without one). A template that read,
#     say, `builtins.getEnv "USER"` would make that promise false.
#   * Persistence is a `microvm.volumes` entry with a RELATIVE image path.
#     microvm.nix resolves it against the runner's working directory (see
#     lib/runners/qemu.nix in the pinned commit -- volumes become `-drive
#     file=${image}` with no path rewriting), which is what lets one closure
#     serve `~/.local/state/nixarchy/microvm/alice/` and
#     `~/.local/state/nixarchy/microvm/bob/` with two different disks.
#
# Two entries break the first rule of that bar: `nixarchy-desktop` imports
# inputs.self.nixosModules.nixarchy, and `nixarchy-clone` imports
# `nixarchy-desktop`. Their purpose IS the nixarchy desktop, so they
# cannot be plain NixOS. A user who outgrows one starts from the flake the
# installer generates, not from this template.
#
# ## Fields
#   label    Shown by whatever names a template (the trigger.vm menu group in
#            #226; nothing reads this field yet).
#   module   A path to a NixOS module. Imported by `lib.mkMicrovm` in
#            flake.nix alongside modules/microvm/guest.nix, which is what
#            supplies everything a template does NOT have to: the shared
#            store, the host-directory share, user networking, autologin, and
#            the runtime hostname. A template imports nothing else nixarchy
#            ships -- see the bar above.
#   probesUnfree
#            Optional. True when the template looks for an unfree package, so an
#            unfree run needs its own runner (#2387).
#   note     What the template gives you and what it costs, same job as the
#            `note` field in every other catalogue here.
#
{
  shell = {
    label = "Shell";
    module = ../modules/microvm/templates/shell.nix;
    note = "A bare NixOS shell with nothing added beyond modules/microvm/guest.nix -- the fastest way to a throwaway prompt, and the template every other one starts from.";
  };

  hyprland = {
    label = "Hyprland";
    module = ../modules/microvm/templates/hyprland.nix;
    note = "A Wayland compositor with grim, tesseract, wtype and foot, plus Chromium forced to expose its accessibility tree and to run on Wayland, on one 1920x1080 virtual monitor. No omarchy shell -- this is plain NixOS, so none of the omarchy commands are here. The first template that asks for a GPU device, and the largest: about 5.2 GiB to realise, roughly a sixth of it Chromium, so the first run is a long one. The guest renders in software (no host GPU is behind its virtio GPU, #1506), so WebGL and other GL-heavy apps are slow. The compositor is a user service started through start-hyprland, which exits 0 even when Hyprland fails, so the unit never reads failed: if a capture comes back empty, check 'journalctl --user -u hyprland' from the ttyS0 console first.";
  };

  hyprland-ai-mirror = {
    label = "Hyprland + ai-mirror";
    module = ../modules/microvm/templates/hyprland-ai-mirror.nix;
    note = "The Hyprland template with ai-mirror inside, so an MCP agent can drive this desktop; control is granted without asking, because starting the VM is the consent. Connect from the host with 'claude mcp add ai-mirror-<name> -- socat - VSOCK-CONNECT:$(cat ~/.local/state/nixarchy/microvm/<name>/vsock-cid):7000' after the first start; each VM picks its own CID, so several can run at once (a declared machine keeps it in /var/lib/microvms/<name>/vsock-cid). The first grant after a cold boot takes up to ~20 s, while Hyprland starts. Its ai-mirror still words things as \"your real desktop\" and \"human-confirmed\".";
  };

  nixarchy-desktop = {
    label = "Nixarchy desktop + ai-mirror";
    module = ../modules/microvm/templates/nixarchy-desktop.nix;
    note = "The stock nixarchy desktop -- its keybindings, bar and omarchy-* commands -- for the guest's dev user, with ai-mirror inside so an MCP agent can drive it; control is granted without asking, because starting the VM is the consent. Connect from the host with 'claude mcp add ai-mirror-<name> -- socat - VSOCK-CONNECT:$(cat ~/.local/state/nixarchy/microvm/<name>/vsock-cid):7000' after the first start; each VM picks its own CID, so several can run at once (a declared machine keeps it in /var/lib/microvms/<name>/vsock-cid). The monitor is Virtual-1 at 1280x800, 8 GiB of RAM and 4 vCPUs. The guest renders in software (no host GPU is behind its virtio GPU, #1506), so GL-heavy apps are slow. Notifications start on do-not-disturb: an agent testing them runs 'omarchy-shell notifications setDnd off'. The largest template: the guest closure is 17.7 GiB, most of which a nixarchy host built from the same revision already has in its store, so the first run on a host without those paths is long. The vsock port opens only once omarchy's first run has finished, about 45 s after a cold boot under KVM and longer under TCG; an MCP client that connects before then fails, so connect after that. Control is then granted within a second or two. Its ai-mirror still words things as \"your real desktop\" and \"human-confirmed\".";
  };

  # The nixarchy desktop again, but as a shadow copy of the owner's own home
  # (#2369). Choosing it is the opt-in: no other template copies anything.
  nixarchy-clone = {
    label = "Nixarchy clone of your desktop";
    module = ../modules/microvm/templates/nixarchy-clone.nix;
    note = "The nixarchy desktop running as a copy of your own home: your settings, browser profiles and logins. Choosing this template is the opt-in, and an agent can create one too. On every launch the host copies $HOME into this VM's state, leaving out Documents, the llm-index database, VM state, private ssh and gpg keys, password stores and caches; add your own exclusions to ~/.config/nixarchy/clone-exclude. The guest mounts the copy read-only under a throwaway layer, so nothing it writes reaches your files. ssh and gpg agents are forwarded by default and the network is open. Sessions and plain-text tokens in the copy (gh, cloud CLIs, browser cookies) are real: a login used or refreshed in the VM stays valid after it stops. Connect an MCP client with 'nixarchy vm mcp-connect <name>', which sends this launch's token; the plain vsock port refuses without it.";
  };

  python = {
    label = "Python";
    module = ../modules/microvm/templates/python.nix;
    note = "python3 and uv, 3 GiB of RAM. Ephemeral like Shell -- run 'uv venv /mnt/host/.venv' if the venv should outlive the VM.";
  };

  podman = {
    label = "Podman";
    module = ../modules/microvm/templates/podman.nix;
    note = "Rootless-capable podman with Docker compatibility. /var/lib/containers is a 20 GiB volume that survives a restart; the rest of the root filesystem does not.";
  };

  node = {
    label = "Node";
    module = ../modules/microvm/templates/node.nix;
    note = "nodejs (LTS) and pnpm, 3 GiB of RAM. Ephemeral like Shell -- run 'pnpm install' inside /mnt/host if node_modules should outlive the VM.";
  };

  # The one template whose point is what it CANNOT do. Note says so in the
  # same register as every other note here: what you get, and what it costs.
  agent = {
    label = "Agent";
    module = ../modules/microvm/templates/agent.nix;
    note = "Shell plus git and curl, and an egress allowlist: nothing in the guest can reach the network except through a local proxy, which only permits the hosts named one per line in the host-side policy/allow-hosts file. HTTPS only -- an ssh:// git remote does not pass.";
  };

  # Agent, with the agents. The unfree one is the reason the note has a
  # second sentence: what you get depends on whether the evaluation that
  # built the runner allowed it.
  agent-claude = {
    # A template that probes for an unfree package must set this, or an unfree run starts without that package.
    probesUnfree = true;
    label = "Agent (Claude)";
    module = ../modules/microvm/templates/agent-claude.nix;
    note = "Agent's egress fence with codex and opencode preinstalled, and api.anthropic.com, api.openai.com, github.com and codeload.github.com allowed without listing them; host-side policy/allow-hosts adds to that. claude-code is included only when unfree is allowed -- NIXPKGS_ALLOW_UNFREE=1 before 'nixarchy vm run', or allowUnfree on a permanent machine -- and is never served by the public cache.";
  };

  persistent = {
    label = "Persistent";
    module = ../modules/microvm/templates/persistent.nix;
    note = "Shell, plus /home on a 10 GiB volume. The volume goes when the VM does ('nixarchy vm rm'); the root filesystem is still thrown away every boot.";
  };

  k3s = {
    label = "k3s";
    module = ../modules/microvm/templates/k3s.nix;
    note = "A single-node k3s server, 4 GiB of RAM and 2 vCPUs. /var/lib/rancher is a 20 GiB volume that survives a restart, so the cluster and its token do; traefik and servicelb are off, and the API is reachable only from inside the guest ('kubectl get nodes' at the console).";
  };
}
