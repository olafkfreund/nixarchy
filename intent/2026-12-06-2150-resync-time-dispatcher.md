---
status: approved
issue: 2150
---

# Intent: Resync the clock when a network connection comes up

## Problem

Quattro `8351a14` ships `etc/NetworkManager/dispatcher.d/90-omarchy-resync-time`. systemd-timesyncd hears about network changes only from systemd-networkd, and Omarchy and nixarchy both use NetworkManager instead. So after a resume, a wrong clock (the RTC reset, or another OS rewrote it) stays wrong until timesyncd's next poll, which can be up to 34 minutes later. Upstream's script restarts timesyncd as soon as a connection with a gateway comes up. nixpkgs' NetworkManager module has no equivalent, and nixarchy does not install the script: edge records it as `divergent` in `data/etc-overlay.nix`.

Separately, the edge carry for #2141 marked migration 1796457399 not needed, on the strength of Folio 0.8.5 and later importing GTK bookmarks themselves. The packaged Folio is 0.8.3, and #2139's bump to 0.8.4 was reverted because Folio had no verified launch probe.

## Proposed outcome

- On edge, an Omarchy machine running NetworkManager and timesyncd resyncs its clock when a connection with a gateway comes up, as on Arch.
- Folio is 0.8.6 and has a verified launch probe, so later bumps no longer need a manual review. The ledger row for 1796457399 describes the Folio that actually ships.

## Affected users and systems

Edge machines (the dispatcher exists only in quattro), and every machine that installs Folio.

## Constraints

- Mode A: nothing new to opt into, and no new option.
- Nothing changes on a machine that turns timesyncd off, for example to use chrony.
- `main`'s tag pin is unchanged: the script does not exist there.
- Edge's next merge of `main` must not conflict on the rows the #2141 carry added.

## Open questions

None. The owner pre-approved the work in this session.
