---
title: AI
---

# AI

Omarchy's agent tooling — the lazy-loaded launchers, the default agent, the
agents panel in the top bar, crash diagnosis, the local-LLM recommendations —
is upstream's tree running unchanged. `omarchy default agent <name>`,
`Super + Shift + Ctrl + A`, `omarchy agent prompt "..."`,
`omarchy agent crash <pid>`, `omarchy toggle crash-capture` and the
`omarchy-agent-*` commands all work as
[the upstream page](https://omarchy.org/manual/ai/) describes them, and that
page is the reference for how to use them.

Two things differ, and the second matters more than it looks.

## The desktop apps are declared, not installed

The `Install > AI` rows (ChatGPT, LM Studio, Ollama) do what every
Install row does here: they queue the app in `~/.config/nixarchy/apps.nix`, and
`nixarchy-apply` rebuilds. See
[the philosophy page](philosophy#what-this-does-to-the-install-menu).

The HEY CLI is packaged as `hey-cli` and installs its binary as `hey`. It has
no Install row yet because the Omarchy release nixarchy vendors ships none, so
enable it from your flake:

```nix
programs.nixarchy.apps.hey-cli.enable = true;
```

## The skills are rewritten, because upstream's would lie

Omarchy ships a few agent skills, `omarchy` first, and symlinks them into the
skill directories of Claude Code, Codex, Pi and the generic `~/.agents/skills`
location, so most harnesses load them automatically. nixarchy keeps the
mechanism — every directory under `$OMARCHY_PATH/default/agents/skills/` is
symlinked into `~/.claude/skills`, `~/.agents/skills` and
`~/.pi/agent/skills`, leaving out upstream's `~/.codex/skills` because Codex
reads `~/.agents/skills` too and would list every skill twice — but ships
twenty-six skills instead of upstream's few, and ten Nix skills beside them:

| skill | owns |
|---|---|
| `nixarchy` | the desktop: `~/.config/hypr/`, `~/.config/omarchy/`, terminal configs, themes, keybindings, the bar, idle and lock, the `omarchy` commands |
| `nixos` | packages and everything outside `~/.config/`: services, users, hardware, boot, networking, fonts, Home Manager, the flake, rebuilds and rollback |
| `nixos-gpu` | NVIDIA/CUDA, AMD/ROCm, Intel, and the three layers a working GPU actually needs |
| `nixos-ai` | Ollama, Open WebUI, llama.cpp, model sizing, pointing an agent at a local endpoint |
| `nixos-services` | systemd units, firewall and ports, containers, and reading a failed rebuild |
| `nixos-secrets` | agenix, sops-nix, `*File` options, and why a leaked secret is rotated rather than deleted |
| `nixos-performance` | kernel, zram, governors, storage, Nix build speed, boot time |
| `nixos-security` | firewall and nftables, SSH, sudo, systemd sandboxing, kernel hardening |
| `nixos-doctor` | the whole-machine sweep to run before forming a theory |
| `nixos-config-repo` | getting the configuration into git, and keeping it there |
| `nixos-android` | mirroring a phone with scrcpy over USB or Wi-Fi, and Waydroid in a container |
| `nixos-binaries` | why a downloaded binary or a pip wheel will not run, and the ladder out: nix-ld, envfs, AppImages, an FHS environment, a box |
| `nixos-gaming` | Steam and Proton, the 32-bit graphics stack, controllers, gamescope, RetroArch and the launchers |
| `nixos-fleet` | one flake and several machines: the `hosts/<name>/` layout, sharing without coupling, pulling on a timer, deploying with `--target-host` |
| `devenv` | per-project environments: `devenv.nix`, the lockfile, and whether a tool belongs to the project or the machine |
| `omarchy-diagnose-crash` / `diagnose-crash` | working out why a process dumped core, and where to report it if it is a distribution bug |
| `omarchy-app` | scaffolding a C++ and Qt Quick desktop app that follows the Omarchy theme (upstream's, new in 4.5; nixarchy rewrites its packaging half so the app is built with Nix: `nix develop`, `nix run`, and a flake you add to your configuration) |
| `omarchy-make-app` | `omarchy-app` under its quattro name, with the same Nix rewrite of its packaging half |
| `omarchy-make-game` | a browser game or 3D toy as one HTML file with three.js, played from Game Vibes (upstream's, new in quattro; was `web-game`) |
| `omarchy-make-plugin` | a shell plugin in QML under `~/.config/omarchy/plugins` (upstream's, new in quattro) |
| `omarchy-make-screensaver` | a QML screensaver under `~/.config/omarchy/screensavers`, drawn on the GPU in the theme's colors (upstream's, new in quattro) |
| `omarchy-make-theme` | a theme's palette and wallpapers under `~/.config/omarchy/themes` (upstream's, new in quattro) |
| `omarchy-computer` | see and operate desktop apps on your behalf
| `omarchy-browser` | do a task on the web in the agent's own browser
| `omarchy-contribute` | reporting a bug or sending a fix, routed to Nixarchy for NixOS problems and to Omarchy otherwise (upstream's, new in quattro) |
| `ai-mirror` | testing an app or driving a desktop: asks whether to use a disposable microVM (`nixarchy-desktop`) or the real desktop, then runs that path, with `mirror-vm` for the guest |
| `microvm-sandbox` | choosing, running, and cleaning up disposable MicroVMs for builds, tests, and agent workloads, with file staging and worktree sharing |

Each is written against the modules on the disk rather than from memory. That is
not fastidiousness: it caught `services.ollama.acceleration`, which was removed,
and `services.ollama.models`, which was renamed to `modelsDir`. Both are still
written confidently by current models, and both fail evaluation.

The split follows the boundary the rest of this manual keeps drawing: what is
under `~/.config/` is yours and takes effect on save; what is declared in the
flake only changes at a rebuild. An agent that does not know which side of that
line a request falls on will do the wrong kind of change, and the wrong kind is
the one that silently does not last.

### The Nix skills

The sixteen above are nixarchy's, and they stop at the edge of this desktop.
Beside them the machine installs [nix-skills](https://github.com/olafkfreund/nix-skills),
which covers Nix itself -- the language, nixpkgs, Home Manager, and the tools
around them -- written against the upstream manuals rather than from memory:

| skill | owns |
|---|---|
| `devenv-project` | `devenv.nix` and `devenv.yaml` themselves: languages, tasks, services, the lockfile, shell activation |
| `home-manager` | Home Manager as its own system -- on NixOS, on nix-darwin, or standalone |
| `microvm-nix` | declarative microVMs with microvm.nix inside a flake |
| `nix-darwin` | macOS system configuration and `darwin-rebuild` generations |
| `nix-language` | the language: scope, laziness, functions, strings, paths -- against versioned upstream references |
| `nix-workflow` | which command to reach for, finding store paths and libraries, development shells, debugging a build |
| `nixos-coding-agents` | choosing, installing and sandboxing coding agents: llm-agents.nix packages, agent-images containers, agent-box workspaces |
| `nixos-operations` | running a NixOS system: rebuild modes, generations and rollback, upgrades, cleaning the store, boot and service problems |
| `nixos-wiki` | the retained NixOS Wiki, and checking a page still applies before believing it |
| `nixpkgs-development` | package expressions, build helpers, overrides, overlays, and the `lib` API against the pinned package set |

Names are not shared between the two sets: one of nixarchy's own always wins,
and a skill you wrote by hand under `~/.agents/skills/` wins over both. When
one is left alone the activation says so rather than replacing it.

Turn them off with:

```nix
programs.nixarchy.nixSkills = false;
```

The links go at the next rebuild; nothing you wrote yourself is touched.

## The agents are given a server that knows NixOS

Skills tell an agent how this machine is shaped. They cannot tell it whether
`services.foo.enable` exists — that is a fact about nixpkgs on the day you ask,
and it is the fact models are worst at. Nix is lazy and untyped, the public
corpus of it is small, and option names are not guessable, so a confident
sentence naming an option that does not exist is the normal failure rather than
an unusual one.

So nixarchy declares [mcp-nixarchy](https://github.com/olafkfreund/mcp-nixarchy)
— a fork of mcp-nixos — in the agents that can take one. It answers package and
option questions against the real sets — nixpkgs, NixOS options, Home Manager
and nix-darwin — so the answer comes from the index rather than from memory,
and on an installed machine it also answers nixarchy's own options and manual
from `/etc/nixarchy`, for the version actually running.

Three agents get it, each in the file that agent actually reads, and a
fourth, pi, on a machine that has it:

| agent | file | key |
|---|---|---|
| Claude Code | `~/.claude.json` | `mcpServers` |
| Codex | `~/.codex/config.toml` | `[mcp_servers.nixos]` |
| opencode | `~/.config/opencode/opencode.json` | `mcp` |
| pi (only where installed, 0.99.2 or newer) | `~/.pi/agent/mcp.json` | `mcpServers` |

One of the skill directories above gets nothing, and that is deliberate rather
than an omission: `~/.agents/skills` is a generic convention with no single tool
behind it and no MCP configuration file. Writing one anyway would put a file on
your disk that nothing reads. Pi used to be the second case; since 0.99.2 it
documents `~/.pi/agent/mcp.json`, so it gets the file — but only when `pi` is in
`programs.nixarchy.localAi.agents` **and** the installed pi is 0.99.2 or
newer: nixarchy's current pin is older than that and does not read the file,
so the writer stays off until nixpkgs' pi catches up.

Nothing is clobbered. Each file is merged into key by key — a server you
declared yourself survives, and so does everything else in the file. Turn the
whole thing off with:

```nix
programs.nixarchy.mcp = false;
```

That switch is only the NixOS server. **ai-mirror**, which lets an agent see and
drive your desktop, has its own, and it is off:
`programs.nixarchy.aiMirror.mcp = true;` connects the same agents to it; it can also
[work in a window you are not using](plugins#ai-mirror).
The two are independent. Read [what the yes does not cover](plugins#ai-mirror)
before you turn it on.

### Why `omarchy` could not ship as-is

Upstream's skill is written for Arch. It points the agent at
`/usr/share/omarchy`, which does not exist here, and its decision framework
answers "install a package" with `omarchy pkg add`. On nixarchy that command
prints the declarative route and exits 1; it installs nothing. An agent
following the upstream skill would run it, see a non-zero exit, and either
retry with `pacman` — absent — or fall back to `nix-env -i` or `nix profile
install`, which "work" and then vanish at the next rebuild. That is the one
failure mode that looks like success, so the skill is renamed `nixarchy` and its
front page rewritten rather than patched.

Rewriting it wholesale leaves a second problem, which `data/skill-parity.nix`
answers: upstream's own `SKILL.md` can gain a section, lose one, or have one
rewritten at any bump, and a replacement performed without reading it would
never notice. The manifest carries one row per upstream heading and per command
group — `preserved`, `adapted` or `omitted`, with a reason where the content is
gone and an `anchor` string that has to be findable in this port's skill where
it is not — and `checks.skill-parity` fails in both directions plus on a pinned
digest, so the decision is forced at bump time rather than found by a user. The
idea and the anchor-proof shape come from [zicochaos/omarchy-nix][zon] (MIT).

[zon]: https://github.com/zicochaos/omarchy-nix

`nixos` is new and owns the install question outright. Its first rule is that
a request that would normally end in an install command ends in a file edit and
a rebuild instead, and it ranks the routes: `nixarchy-app-enable <id>` then
`nixarchy-apply` for an app the Install menu knows; a flake edit and
`nixos-rebuild switch` for anything else; `nix shell nixpkgs#<pkg>` for a
throwaway try that is not meant to be a change to the machine.

`omarchy-diagnose-crash` (`diagnose-crash` on the tag) keeps upstream's name because `omarchy-agent-crash` reads that path
literally. Its body is upstream's with three corrections: there is no public
debuginfod serving nixpkgs builds, so symbols only resolve if the machine runs
`nixseparatedebuginfod`; "what changed recently" is answered by
`nix profile diff-closures --profile /nix/var/nix/profiles/system` rather than
package mtimes, and `sudo nixos-rebuild --rollback switch` tests the theory; and
a confirmed bug has two possible homes, nixarchy for anything NixOS-specific and
Omarchy for anything that would happen identically on Arch.

### The one thing an agent must be told

A rebuild does not update the session the agent is running in.

`OMARCHY_PATH` and `PATH` are set at login and point at whichever store path was
current then. `nixos-rebuild switch` installs a new package at a *new* store
path and cannot reach into a session that already exists. Every `omarchy-*`
command the desktop runs — every keybinding, every menu row — comes from the old
build until you log out and back in. Home Manager deploying `~/.config/hypr` is
a symlink swap into the store, which Hyprland's auto-reload does not notice, so
that needs `hyprctl reload` too.

Humans lose an evening to this. An agent loses it faster, because its natural
verification — run the script at its full installed path and see that it works
— *passes*, while the keybinding still runs the old one. The `nixarchy` skill
spells out the check:

```sh
echo "$OMARCHY_PATH"
readlink -f /run/current-system/sw/bin/omarchy | sed 's|/bin/omarchy$||'
```

If those differ, the fix is applied and the session is stale. `nixarchy-doctor`
reports the same thing under **Session**. Without this in the skill, an agent
that has just made a correct change will conclude it did not work and start
undoing it.

### Treat the skills as upstream does

Upstream's advice stands: run in plan mode first, and different models use a
skill to different effect. The rollback advice changes, though. Upstream says be
ready to run `omarchy reinstall configs` if the agent makes a mess; here
`omarchy reinstall` cannot finish, because it runs `pacman -Suu` first and the
shim refuses. For desktop config, `omarchy refresh <app>` restores a stock
file. For anything the agent changed in the flake,
`sudo nixos-rebuild --rollback switch` puts back the previous generation.

## Asking the machine to do something with them

A skill only helps if something loads it. **Menu ▸ Trigger ▸ Ask** is ten rows
that do — *What's wrong?*, *Make it faster*, *Am I exposed?*, *Disk is full*,
*GPU not working*, *What changed?*, *Back up my config*, *Install something*,
*Ask anything* — each routed to the skill that answers it.

![The Ask menu](../img/desktop/menu-ask.jpg)

The prompts live in `nixarchy-ask`, not in the menu JSON, so they can be read
and corrected as text. Each names its skill, because a model follows a skill it
has been handed far more reliably than it chooses one from nine descriptions;
moving that decision out of the model and into a file makes it reviewable. Every
prompt also says measure first, propose before changing.

None of them names an agent. They go through `omarchy-agent-prompt`, so the same
row works with Claude, Codex, opencode, Pi or a local model, and keeps working
when you switch.

![The Default Agent menu](../img/desktop/menu-default-agent.jpg)

Choosing one installs it declaratively — `nixarchy-pkg-add` and a rebuild —
rather than fetching a binary into `~/.local` that nothing records. Antigravity
is in the list because Google deprecated `gemini-cli` in its favour. Kimi,
MiniMax Code, Freebuff, Command Code, Ori and Hermes are not in nixpkgs: their
rows say so, name their package in `numtide/llm-agents.nix`, and leave your
current default alone. A row opens a terminal whenever it has something to tell
you.

Upstream's Claude entry also offers to install the Claude browser extension.
Here that is a NixOS option:

```nix
programs.chromium.enable = true;
programs.chromium.extensions = [ "fcoeoabgfenejglbffodgkkbkcdhcgfn" ];
```

This reaches Chromium, Chrome and Brave, but not Edge. Because `extensions`
becomes `ExtensionInstallForcelist`, it force-installs the extension so the
browser will not let you remove it; installing from the Web Store is the
removable route.

On edge, if you install Chrome, Omarchy's three extensions (`copy-url`,
`yt-dlp` and `whatsapp-slim`) and its browser policy are installed by managed
policy too, beside any `programs.chromium.extensions` you declare, and any
policy you set in `programs.chromium.extraOpts` wins over ours.

Nothing is ticked there because nothing is installed on that machine. Upstream's
tick asks whether an agent was *picked*, which on Arch is the same question;
here a rebuild sits in between, so it asks whether the command exists.

On edge, the picker moved from **Setup ▸ Default ▸ Agent** to **Agent ▸
Harness** (a root **Agent** menu beside **Make something**, with **Harness**
and **Instructions**), and `Super + Ctrl + X` opens the agents panel. Picking a
default agent on edge also runs `omarchy agent instructions` to link that
harness's global instructions file to the shared `~/.agents/AGENTS.md`. A file
Home Manager manages, a harness file that is already a symlink, and a file
inside a Home Manager-linked directory are left alone; a regular file with
different rules is kept as `<file>.bak`.

## Nixi, on SUPER + H

`SUPER + H` (or the ✨ in the bar) opens **Nixi** (as does Menu ▸ Nixarchy ▸ Nixi), the nixarchy guide: a card
you ask "how do I…" in plain words. Before every question it searches a local,
hash-verified copy of this manual and Omarchy's, so the answer to "how do I
install an app" is `apps.nix` and `nixarchy apply`, not `pacman -S`. It can
also look at your machine, so "how full is my disk?" gets your real numbers.

![Nixi on the default desktop: an install question answered with the Packages panel, a written FAQ answer, then in Mechanic the whole command shown for approval, and the change undone](../img/features/nixi.gif)

It has two trust levels. **Guide**, the default, explains and changes
nothing: every permission request is cancelled before it reaches you.
**Mechanic** (`/mechanic`) makes the change for you, and every step needs your
**Allow**. `/tour` and `/learn` work with no agent at all.

At Guide, secret files such as `~/.ssh`, credentials, `.env` files and
`/run/agenix` stay away from the agent's file tools and shell. Guide refuses
Codex, which can read them without asking: use Claude, or switch to Mechanic.
In either level, an agent that goes silent for five minutes (fifteen while a
tool runs) ends the conversation with an error, and the card offers a new one
instead of hanging.

Its menu search merges rows the way the stock menu does, so a partial override
keeps the rest of the row; setting your own `services.nixi.package` gives you
upstream's merge instead.

[Nixi's own site](https://olafkfreund.github.io/nixi-nixarchy/) walks through a
first session, and its [README](https://github.com/olafkfreund/nixi-nixarchy#readme)
covers the options.

### The snowflake companion

There is also a snowflake companion: a small snowflake on your desktop that
listens and talks back. It asks only through Nixi's bridge, so it follows
Guide and Mechanic like the card does. By voice it can ask how a herdr session
is doing and open it; sending text to one needs a click in Mechanic, and never
happens at Guide. It is off by default; turn it on in Home Manager:

```nix
services.nixi.companion.enable = true;
```

Bind it to keys in `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + ALT + S", "Nixi companion: show or hide", "nixi-companion")
o.bind("SUPER + ALT + SHIFT + S", "Nixi companion: listen", "nixi-companion listen")
```

What it leaves out is in the [README](https://github.com/olafkfreund/nixi-nixarchy#the-snowflake-companion-optional).

### Both voices on one desktop

Oma (`programs.nixarchy.voice`) and the snowflake companion can both listen
for a wake word:

```nix
programs.omarchy-voice.settings.ears.wake_word = "oma";
services.nixi.companion.enable = true;
```

They share one floor, a lock file in `$XDG_RUNTIME_DIR`
(`nixarchy-voice-floor.lock`). Whoever is speaking holds it, so only one voice
talks at a time, and each ignores what it hears during the other's turn. If a
speaker crashes, the floor frees itself.

Both are still listening, which costs two idle microphones and two
speech-to-text models, and the companion listens for its own word by default.
With both on, nixarchy warns at build time. For one voice, switch off one of
the two options above.

### If you installed Claude some other way

[Nixi's panel](#nixi-on-super--h) — the one `SUPER + H` opens — talks to agents over **ACP**. Claude
and Codex each need a separate adapter package for that; OpenCode speaks it
itself. nixarchy pins what the first two agents need on every machine, and
Claude's conditionally:

| agent | what it needs | pinned |
|---|---|---|
| opencode | no adapter — it speaks ACP itself, as `opencode acp` | always |
| codex | `codex-acp` | always |
| Claude | `claude-agent-acp` | only when `apps.claude-code` is enabled, **or** `defaultAgent = "claude"` |

Claude's is conditional because `claude-agent-acp` and `claude-code` together
are 651 MiB of a public 5 GB cache, for two packages that are fetched rather
than built. A machine that does not use Claude should not carry them.

The gap is a machine that uses Claude **without installing it through Nix** —
from your own mise, npm, or the official installer into `~/.local/bin`. Nothing in the
configuration records that, because the choice lives in
`~/.config/omarchy/defaults/agent`, which is written at runtime. Both halves of
the condition read false, no adapter is pinned, and the first sign of it is
`SUPER + H` reporting:

    Claude Code's ACP adapter (claude-agent-acp) is not on the system PATH.

The rebuild says nothing, because from the configuration's point of view
nothing is wrong.

Ask for it explicitly, with nixi's own option, **in your Home Manager
configuration** — `services.nixi` is a Home Manager option, not a top-level
NixOS one:

```nix
services.nixi.agents = [ "claude" ];
```

That merges with what nixarchy already sets rather than replacing it, so
opencode and codex stay.

**Know what it brings.** This pulls nixpkgs' `claude-code` into the closure,
and needs unfree allowed — nixarchy turns that on by default (see
[Unfree software](other-packages.md#unfree-software)), and on a machine that
refuses unfree the adapter cannot be pinned at all.

**It does not replace the Claude you already have.** The adapter wraps itself
with `--set-default CLAUDE_CODE_EXECUTABLE`, which only applies when nothing
else set it, and nixi sets it explicitly from your `PATH`. So the `claude` in
`~/.local/bin` is still the one that runs; the Nix copy is a dependency you
carry, not a second Claude in use.

And an activation does not reach a shell that is already running. After the
rebuild, `omarchy-restart-shell` — or the panel keeps reporting the old state.

## In Neovim

The agents you select in the Install menu follow you into the editor nixarchy
ships. For each of Claude Code, Codex, Gemini CLI and OpenCode that is
selected, a spec is written once into `~/.config/nvim/lua/plugins/` importing
LazyVim's own `ai.sidekick` extra — LazyVim maintains it, nothing here pins a
third-party plugin — and adding one key:

| key | opens |
|---|---|
| `<leader>ac` | Claude Code |
| `<leader>ax` | Codex |
| `<leader>ag` | Gemini CLI |
| `<leader>ao` | OpenCode |
| `<leader>aa` / `<leader>as` / `<leader>at` … | sidekick's own: toggle, select, send this, and the rest |

`<leader>a` is cloud: large, and it costs money. `<leader>o` is the local
model, when `localAi` is on and `pi` is among its agents — small, private,
free, and reachable by muscle memory when the network is not:

| key | does |
|---|---|
| `<leader>oo` | toggle pi, which `localAi` already points at Ollama |
| `<leader>ot` | send this — the function or line under the cursor |
| `<leader>ov` | send the selection |
| `<leader>op` | pick a prompt |

An agent you did not select gets no spec, and every file is yours to delete.
Sidekick's next-edit suggestions are off, because they need the Copilot
language server, which is not on the machine.

Want something that talks to Ollama directly, a completion plugin, a different
chat window? `OLLAMA_ENDPOINT` is in the session environment whenever
`localAi` is on — `http://<host>:<port>/v1`, derived from the port the server
actually bound — and `programs.nixarchy.neovimSpecs` writes the spec for you
under the same once-and-never-again rules. Point the plugin at
`vim.env.OLLAMA_ENDPOINT` and it follows the server.

## Dictation

Dictation types what you say into the focused window. **Superwhisper** is the
default choice, and it arrives only after you choose it: open **Setup >
Default > Dictation** and pick it. You get one screen that says where your
audio goes, then one rebuild. Nothing is downloaded and no traffic starts
before that.

- **Cloud mode** sends your audio, the transcripts and any prompt or context
  the feature needs to Superwhisper, which processes them transiently, per the
  vendor. **Offline mode** transcribes on the device. In either mode the app
  contacts Superwhisper's servers when it starts, before any recording, as
  measured for #1613. You pick a mode on
  the consent screen. The vendor's [terms](https://superwhisper.com/terms) and
  [privacy policy](https://superwhisper.com/privacy) are the authority.
- Crash reports are switched off before the first start.
- The keys are **Alt+Space** (toggle) and **Right Alt** (hold to speak). Omarchy
  binds them only when the chosen engine is installed.
- Superwhisper is unfree. With `allowUnfree` off, **Voxtype** is the engine,
  on the same keys. `programs.nixarchy.dictation.enable` also keeps Voxtype.
- To remove it, use **Remove > Dictation > Superwhisper** in the menu. Your
  preferences, history and models stay where they are.

On the edge channel you can also choose **Omarchy Dictation** or **Hex** in the
same place. Both are free software and work on your machine only. Choosing one
turns it on in your app selection, rebuilds and then selects it; if the rebuild
fails, the engine you had stays.

- **Omarchy Dictation** downloads about 480 MB of models. The first rebuild also
  compiles its speech library, because nothing with a model in it is in
  nixarchy's cache.
- **Hex** is a prebuilt program by Anomaly, which downloads its own speech model.
  Removing it keeps its settings and history in `~/.local/share/hex`.

## The assistant's offline voice

On the edge channel, Omarchy's assistant can speak and listen with no voice
server and no account:

```nix
programs.nixarchy.apps.offline-voice.enable = true;
```

It speaks English and understands 14 languages. It downloads about 415 MB of
models from their publishers and compiles two small libraries once.

With the assistant set to English, or to your desktop's language, what you say is
heard on this machine. If you choose another language in the assistant's own
settings and have paired it with a voice server, it uses that server first, also
when that is another machine. This is not the older **Voice** app
(`apps.omarchy-voice`); you can have both.

## Running the model locally

```nix
programs.nixarchy.localAi.enable = true;
```

Runs Ollama and writes provider configuration for opencode and Pi, so the skills
above work with no account and no network. Which Ollama gets built is derived
from the GPU the configuration already declares — `hardware.nvidia` means CUDA,
`hardware.amdgpu` means ROCm — so it follows the machine rather than needing to
be told twice.

Provider files are *merged* into `~/.config/opencode/opencode.json` and
`~/.pi/agent/models.json` rather than owned, because Omarchy already writes to
the first one and home-manager refuses to clobber it.

**Without a GPU it refuses to build.** Measured on eight cores with `qwen3:8b`,
one question through an agent took five round trips and twenty-five minutes and
still did not finish. Nothing was misconfigured — an agent simply needs several
turns and each turn is minutes. Set `allowCpu = true` if you want it anyway.

### The CUDA cache, on a machine with an NVIDIA card

`cache.nixos.org` carries no `cudaSupport` build — the NixOS Foundation does not
redistribute CUDA binaries — so a machine that turns CUDA on compiles PyTorch
from source, and `magma-cuda-static` alone is around a 10GB closure. nixarchy
adds the community cache for you, on a machine whose configuration declares an
NVIDIA card and nowhere else:

```
https://cache.nixos-cuda.org
```

`programs.nixarchy.cudaCache = false` declines it and builds locally instead. It
follows `programs.nixarchy.binaryCaches`, so somebody who turned all the caches
off does not have to find this one separately. Note that the URL moved off
Cachix in November 2025 — any guide naming `cuda-maintainers.cachix.org` is
pointing at a stale cache.

**And the trap, which costs more than the cache saves.** Narrowing
`cudaCapabilities` to your own card, usually with `cudaForwardCompat = false`,
is real advice that genuinely cuts closure size and compile time — and it takes
you **off** this cache, because what the cache holds is the *default* capability
set. It is a source-build optimisation, and on a machine that could have
substituted everything it makes the rebuild strictly slower. Leave the
capabilities alone unless you have already decided to build locally.

There is no ROCm equivalent: `rocmSupport` means local builds, full stop. The
vulkan Ollama build is how an AMD machine sidesteps that, and `acceleration =
"vulkan"` is how you ask for it.

### Models on the big disk

Weights are multi-gigabyte mutable blobs, and the defaults put them on `/` —
`/var/lib/ollama/models` for Ollama, `~/.cache/huggingface` for everything
else. A laptop with a small root and a big second disk fills the root quietly,
and a full `/` on NixOS is also a machine that cannot rebuild its way out.

```nix
programs.nixarchy.localAi = {
  enable = true;
  modelsDir = "/mnt/data/ollama/models";
  hfHome = "/mnt/data/huggingface";
};
```

`modelsDir` writes `services.ollama.modelsDir` on unstable and
`services.ollama.models` on nixos-26.05 — nixpkgs renamed it, and nixarchy uses
whichever name your nixpkgs declares, because on stable the new name does not
exist and on unstable the old one is an alias that warns. The unit's `OLLAMA_MODELS` is derived from it, so the server and
anything reading its environment cannot disagree. Setting it also asks for a
static `ollama` user and creates the directory owned by it: the service runs
under `DynamicUser` by default, whose uid is allocated at start, so a directory
outside its state directory has no owner to be given to — and a path in
`ReadWritePaths` that does not exist fails the unit's mount namespace outright.

`hfHome` is a session variable, for `huggingface-cli`, a transformers script,
anything you start from a shell. Open WebUI has its own `HF_HOME` under
`services.open-webui.stateDir`, which is the option to move for that one. If you
add systemd hardening or impermanence of your own, both paths need naming there
too — people hit this with `InaccessiblePaths` derived from `/var/lib/*`.

### A chat window over it

```nix
programs.nixarchy.services.open-webui.enable = true;
```

Then <http://localhost:8080>. It is off by default like everything else in the
services catalogue, and it is a thin layer over `services.open-webui`: port,
host, `stateDir` and `openFirewall` stay upstream's options, because those are
the names every wiki page uses. What nixarchy adds is the part that goes wrong
unattended — the UI is pointed at the Ollama this machine actually runs, rather
than at its own built-in guess of `localhost:11434`, which on a host that moved
the port produces a working UI with an empty model list and no error anywhere.

It refuses to build with no Ollama on the machine, and it keeps Open WebUI's
telemetry-off settings, which are easy to lose: upstream keeps them in the
*default* of `services.open-webui.environment`, and an option default is
replaced wholesale the moment anything defines the option.

**The first visitor becomes the administrator.** Leave it on loopback and reach
it over Tailscale; if you do open the firewall, log in once first. nixarchy warns
at build time when `openFirewall` is on.

`nixarchy local-ai` pulls the model, reads the actual VRAM, recommends a size
and tells you the measured tokens per second, which is a better basis for
expectation than a table. It will not recommend anything below 4b: `qwen3:1.7b`
lists the skills and calls tools correctly, then answers from memory while
saying it used them — which is worse than no local model, because the mistake
arrives looking sourced.

## Large models, in Omarchy's runner

```nix
programs.nixarchy.services.agent-local.enable = true;
```

This is the other way to run a model locally, and it is for big cards.
Omarchy ships a runner, `omarchy-local-ai`, that starts a model engine in a
rootless Podman container and hands it your GPU. Turning the option on gives
that runner what it needs: Podman, the `render` and `video` groups for your
user, an unlimited memory-lock limit (the engines pin their weights), the
NVIDIA container toolkit when an NVIDIA driver is declared, and the runner
itself. Nothing is installed on first use, and `omarchy agent local use` checks
these before it downloads anything.

Which to use depends on the card:

| Your GPU | Use |
|---|---|
| About 8 GB (a laptop RTX, say) | `programs.nixarchy.localAi` (Ollama), above |
| A large discrete card | `services.agent-local` |

Each model in the runner's catalog lists the cards it was measured on. The
smallest coding model needs a 12 GB NVIDIA laptop card, and most need more. An
8 GB card runs only extras such as music.

The two do not conflict: `localAi` is Ollama's server and provider files,
`agent-local` is containers, and you can turn on both.

With `localAi` on and `agent-local` off, the **Local** agent (`omarchy-agent`
with `local` as the agent or the default) opens pi on the `ollama` provider for
`localAi.model`; `localAi.agents` must list `pi`. The agents panel lists only
the runner's models, so it shows no Local line without `agent-local`. With
`agent-local` on, Local uses the runner's models instead.

## Putting the configuration in git

```
nixarchy config repo
```

The installer leaves `/etc/nixos` as a repository with one staged tree and no
commit, because committing needs an identity that is not an installer's to
choose. This finishes it: identity, a `.gitignore` that knows encrypted secrets
belong in the repo and plaintext ones do not, a scan for secrets *before* the
first commit, private-or-public as a decision, a remote through `gh` or `glab`,
and an eval-only CI workflow.

It is offered once as a notification after an agent is set up, and a
configuration that is already committed and pushed marks itself done rather than
asking again.

## Copying subscription logins to another machine

`omarchy agent account copy <host>` moves your Claude, Codex and Grok logins over
SSH. The credentials travel on stdin, never in command arguments.

It works to and from machines with `services.envfs` on, which is the default, and
to Omarchy on Arch. The destination needs `services.openssh.enable`.

With envfs off, or on a machine importing the module with `programs.nixarchy.enable`
off, or on plain NixOS, it fails with `/bin/bash: No such file or directory` and
writes nothing. The sender names `/bin/bash` and `/usr/bin/python3` because it can't
know what the far end is, and only envfs makes those resolve on NixOS.

Under envfs those paths resolve through `PATH`, so a `python3` in `~/bin` on the
destination receives the stream. That crosses no privilege boundary: that code
already runs as the account receiving the logins. If an import fails partway, the
providers already copied stay copied.

## Giving an agent less than the whole machine

Two things this desktop has that are worth knowing before you hand an agent a
terminal, because neither is advertised and both are free.

**An agent's damage to the system is one command to undo.**

```sh
sudo nixos-rebuild --rollback switch
```

or the previous generation in the boot menu. Whatever it added, removed or
reconfigured *through the system's configuration* is gone, atomically. It
does not touch your home directory, your working tree, or anything installed
imperatively — but it is why "let it edit my configuration" is a much smaller
bet here than on a distribution where the change is not reversible.

**And it can be given a machine instead of yours.** `nixarchy vm create
review-bot --template agent` boots a MicroVM whose only view of this machine
is the read-only `/nix/store`, a writable work directory and a separate
read-only policy directory — and whose network reaches nothing but the hosts
you list, one per line, in the host-side `policy/allow-hosts` file. Your model
endpoint and your git remote, and nothing
else; not even DNS for anything else.

[Sandboxes ▸ Running an agent that cannot phone home](sandboxes#running-an-agent-that-cannot-phone-home)
is the page for it, including an honest list of what it does not contain.

## Reaching an agent from your phone

Claude Code and Codex can run in the background, so that you go on working with this
machine from another device, also after a restart with nobody logged in. It is off
until you turn it on.

**Know what it opens up.** Anybody who is signed in to the same claude.ai or ChatGPT
account can read and change everything your user can, from anywhere. Turn on two-factor
sign-in for that account first.

```nix
programs.nixarchy.services.agent-remote = {
  claude = {
    enable = true;
    directory = "/home/me/Work"; # where Claude Code works; there is no default
  };
  codex.enable = true;
};
```

Turn on one or both, and rebuild. Then sign in, once:

- **Claude Code**: run `claude auth login` with your claude.ai account. Then run `claude`
  in the folder you named and accept it. Then run `claude remote-control` there, answer `y`
  to its one-time question and press `ctrl+c`.
- **Codex**: run `codex login` with your ChatGPT account. If Codex keeps the sign-in in the
  desktop's keyring, it cannot be read before you log in: put
  `cli_auth_credentials_store = "file"` in `~/.codex/config.toml` and sign in again.

Start it, or restart the computer:

```sh
sudo systemctl start nixarchy-agent-claude nixarchy-agent-codex
```

Codex also has to be paired with each other device, once, while the service runs:
`codex remote-control pair` prints a code to enter there, and the code soon expires.

An agent that does not start says why:

```sh
journalctl -u nixarchy-agent-claude -u nixarchy-agent-codex -b
```

What it cannot do:

- It has no desktop: no windows, no keyring and none of your user services.
- The service, and everything it starts, cannot use `sudo`, even if you need no password for
  it. Rootless containers do not work in it either. To allow both, set
  `systemd.services.nixarchy-agent-claude.serviceConfig.NoNewPrivileges = false`.
- It asks the same permission questions as in a terminal. No option here skips them.

To turn it off, remove the lines and rebuild. Nothing stays behind: this does not use
lingering, unlike Omarchy's own service. If you want an agent that sees less than all
your files, use a sandbox, as in the section above.

## Pointing your own AI at nixarchy

Ask any assistant about nixarchy cold and it answers from what it absorbed
about Omarchy on Arch — which is wrong in exactly the way that matters here:
apps are declarations, not `pacman -S`, and nothing installs until a rebuild.

So this repository publishes a file written for language models:

```
https://olafkfreund.github.io/nixarchy/llms.txt
```

Hand it over and the answers change:

| your assistant | what to do |
|---|---|
| Claude, ChatGPT, Gemini — anything with web access | Paste the URL: *"Read this and answer my nixarchy questions from it."* |
| An assistant with no web access | Open the URL, copy the file, paste it in as reference |
| Claude Code, Cursor, or another agent in a checkout | Point it at `docs/llms.txt` — it is a normal file in the tree |
| The assistant on a running nixarchy machine | Nothing. It already reads the skills described above. |

It carries the install model, the two ways in and which one is mature, the
commands, and the manual's layout — deliberately including the caveat that
the ISO installer is the least settled part, so an assistant does not
recommend it to somebody who already runs NixOS.
