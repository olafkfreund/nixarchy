# §2. A bug found by hand is not fixed until something can see it: history and cases

Moved verbatim from the root [`AGENTS.md`](../../../AGENTS.md) (#2302). The rule
itself stays in the root's §2, in a line or two; this page keeps the
incidents, measurements and reasoning behind it. Section references below
("§N", "above", "this file") are to the root as it stood when the text
was written.

## 2. A bug found by hand is not fixed until something can see it

§1 governs checks you write. This is the same argument one step earlier, about
a bug nobody had written a check for.

#202: screen sharing failed in **every** application on the Omarchy session,
silently — no dialog, no error. `config/hypr/xdph.conf`, seeded into
`~/.config/hypr`, sets `custom_picker_binary = hyprland-preview-share-picker`;
upstream declares that binary in its **Arch** package list, which nothing on
NixOS reads. The portal execed a command that did not exist, got `SHAREDATA
returned selection -1`, and tore the session down. It was found by the
maintainer trying to share a screen. Under the rules as they stood it would
have been "fixed" by adding one package, and the next silent portal failure
would have been just as invisible.

So: a user-visible bug found by using the thing is not fixed until the
subsystem it broke has gained a probe, at the highest layer that can see it.
The layers, highest first:

- **static checks**, on every pull request — cheapest, and where "the config
  names something that does not exist" belongs;
- **`checks.session`**, which boots a real desktop — screen sharing is
  answerable here;
- **`pkgs/verify.sh`**, for what only real hardware can answer — Bluetooth
  pairing is answerable nowhere else.

And the rule the same incident produced: **anything we ship that names
something else needs a list, or a check, saying that something exists.**
`pkgs/omarchy/default.nix` carries an explicit runtime list for precisely this
— *"Everything the 438 scripts in bin/ invoke. Kept explicit rather than
pulled from a generated file: a missing entry should be a readable diff"* — and
`build.yml` asserts that a set of those resolve. The script side had a list and
an assertion; the config side had neither. #202 lived exactly in that gap, and
#204 is the same defect in mirror image: `satty` ships as a runtime dependency
and no config names it.

The quieter form is **a setting the tool does not read.** #656 asked for four
nixd settings copied from a configuration that worked daily; nixd's parser
maps four keys and none of them were among those. They had never done
anything — nixd ignores unknown keys, so there was no failure to notice, and
"it works on my machine" was true and meant nothing. Before shipping a setting
copied from somewhere, find the line in the tool that reads it; and a check
that greps the generated config for the key proves only that the key was
written.

A `buildEnv` model of `PATH` said a profile script would beat Omarchy's
low-priority copy, but Hyprland's `default/hypr/envs.lua` prepends
`$OMARCHY_PATH/bin`, so keybindings resolve the tree's script first. Only a
booted check reading the compositor's own `PATH` could tell (#2205).
