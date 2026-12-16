# §14. Coexist with the user's own config: history and cases

Moved verbatim from the root [`AGENTS.md`](../../../AGENTS.md) (#2302). The rule
itself stays in the root's §14, in a line or two; this page keeps the
incidents, measurements and reasoning behind it. Section references below
("§N", "above", "this file") are to the root as it stood when the text
was written.

## 14. Coexist with the user's own config

Nixarchy runs beside a user's own NixOS configuration, not instead of it, and
that promise has a specific way to break: nixarchy sets an option the user
also sets, in a merged environment with no obvious owner. #1162 reported it;
#1163 was the fix, for `hardware.graphics.extraPackages` colliding with
nixarchy's own Mesa. Found on the owner's own machine, after a PR had already
described the risk in prose and nothing had checked it.

Two failure modes, from two different merges, and they fail differently:

- **`hardware.graphics`'s merged envs** (`nixos/modules/hardware/
  graphics.nix`, `pkgs.buildEnv` with no `ignoreCollisions`) fail the
  **build**, loudly, the moment two packages ship the same file.
- **`environment.systemPackages`'s merged env** (`system.path`,
  `nixos/modules/config/system-path.nix`, `ignoreCollisions = true`) resolves
  a clash **silently**, by `meta.priority` then list order — one package's
  file shadows the other's, and nothing says so.

The rule: **a *Coexistence* section in the spec, answered by a fixture in
`tests/coexistence/fixtures.nix`, plus an assertion or a warning where one is
warranted.** `checks.coexistence` runs these fixtures against the reference
config. Never answer coexistence with only a sentence in a PR — that is what
#1162 shipped, and it was not enough until #1163 gave it a fixture that could
fail (§1).

Adding a fixture with every coexistence bug found is the standing rule, the
same shape as `tests/graphics-mesa-clash.nix`'s own fixtures. A fixture that
cannot fail is worse than none (§1): if no failing case exists for a
coexistence concern (fonts, as of #1164 — no file-name collision has ever
been found), it stays undocumented in the fixtures until one is.

A changed default for an option a user commonly sets is announced in the
release notes and the Discussions post, with the migration step — the same
rule `announce-features-in-discussions` already carries, extended to
defaults nobody asked to change.

`system.path`'s collision rule is about **file names**, and a provider is not
always one. D-Bus picks a service by the `Name=` inside the file, so two files
named differently that claim the same bus name both survive the merge, and
dbus-broker keeps whichever it reads first. #2205 installed a chosen
`org.freedesktop.FileManager1.service` expecting it to shadow Folio's, which is
`org.omarchy.folio.FileManager1.service`; the system path held three providers
and the test passed only because the stand-in's name was read first. Count
providers by what the consumer reads, not by path.
