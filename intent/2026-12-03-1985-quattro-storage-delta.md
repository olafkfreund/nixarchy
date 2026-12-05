---
status: approved
issue: 1985
author: OlafKfreund
---

# Intent: Carry the newer Quattro storage and Tiny changes

## Problem

Quattro moved from `cb2febca` to `e52b69d` while the earlier carry was being
verified. The new revision adds removable-drive commands, renames the Tiny
system command, and changes the notification and login surfaces.

## Proposed outcome

Edge can follow the new source once its changed commands have a tested NixOS
disposition. An explicit drive operation must respect existing NixOS mount
ownership. Tiny remains unavailable and the regular desktop login keeps
working.

## Affected users and systems

Nixarchy Edge users, people who unlock removable drives, and users of the
greetd or explicit SDDM login backend.

## Constraints

Preserve published Edge ancestry, guest and host data, and the verified
fallback. Reuse the existing NixOS policy for system storage, permissions
and boot. Verify the previous candidate and supported stable source as well
as the new source.

## Open questions

None.
