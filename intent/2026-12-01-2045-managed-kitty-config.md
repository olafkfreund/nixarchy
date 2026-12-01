---
status: draft
issue: 2045
author: olafkfreund
---

# Preserve Home Manager–managed terminal configs

## Problem

Home Manager links a user's declared Kitty config into their home. Nixarchy's pinned theme engine runs its terminal bridge after Home Manager links the generation. The bridge copies the linked file, adds a runtime theme include, and moves the copy over the link. The regular file can then block the next Home Manager activation.

I reproduced the link replacement and runtime directive in a disposable directory using the bridge from the current Nixarchy pin. The pinned Home Manager collision check accepted the generation symlink before the bridge ran, then refused the regular file it left at the same path. Foot and Ghostty showed the same behavior through the shared bridge.

## Proposed outcome

Home Manager retains ownership of the Kitty config through successive rebuilds. The shared bridge preserves the links and their contents for Kitty, Foot, and Ghostty. Users can still include Omarchy's runtime theme from their declared config. The bridge continues to seed the runtime include for users who have no terminal config.

## Affected users and systems

Nixarchy users with the theme engine enabled and a linked Kitty, Foot, or Ghostty config. The writer lives in the `nixarchy-omatheme` input's Home Manager activation.

## Constraints

- Preserve the linked user's settings and the contents of existing regular configs.
- Verify the behavior through two activations, and check that the bridge still seeds a usable config when no config exists.
- Keep the recovery procedure for an already replaced link explicit and preserve any user edits in the regular file.

## Open questions

None.
