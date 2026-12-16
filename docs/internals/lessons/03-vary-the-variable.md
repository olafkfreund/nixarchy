# §3. Vary the variable that matters: history and cases

Moved verbatim from the root [`AGENTS.md`](../../../AGENTS.md) (#2302). The rule
itself stays in the root's §3, in a line or two; this page keeps the
incidents, measurements and reasoning behind it. Section references below
("§N", "above", "this file") are to the root as it stood when the text
was written.

## 3. Vary the variable that matters

§1 is about a check that cannot fail. This is its wider form: **a check that
cannot vary proves nothing about the variable it holds constant** — and it will
pass, at every priority, with the bug fully present.

Five bugs in one day, every one found by a tester on real hardware, every one
invisible to a green suite. Not one of them was a missing check.

Every automated install used the username `omarchy` — the one name the image's
baked reference closure cannot diverge from, so every per-user derivation
matched a seeded one. Every disk was `/dev/vda`, never an NVMe with its `p1`
partition names. Every NIC was virtio: no VM in this repository had ever had a
radio, so NetworkManager's entire wireless path had no coverage of any kind.
And every guest reports a virt type, so `nixos-generate-config`'s
`if ($virt eq "none")` branch — where firmware and microcode live — had never
once executed anywhere in CI. Installed machines shipped with no firmware and
no microcode, and the suite was green throughout.

So when a bug arrives from real hardware, the first sentence of the fix is not
the fix. It is: **name the variable that separated that machine from every
machine the suite boots.**

Then vary *that* variable, at the cheapest layer that can reach it:

- an **evaluation** check that enumerates the branch no VM can take —
  `generate-config-surface` reads out everything the virt gate can emit,
  precisely because no VM will ever take it;
- a **stubbed `runCommand`** — `installer-network` fakes rfkill states no guest
  produces;
- a **VM handed the hardware** — `wifi-hwsim` gives one a radio via
  `mac80211_hwsim`.

If no layer can reach it, **say so**. A row in `tests/install-matrix.py` and a
sentence in `tests/AGENTS.md` naming the hole is worth more than a check that
closes it on paper. A documented hole gets tested by a human; an undocumented
one gets tested by a user.
