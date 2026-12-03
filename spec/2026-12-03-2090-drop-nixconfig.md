---
status: approved
issue: 2090
intent: intent/2026-12-03-2090-drop-nixconfig.md
---

# Spec: drop the flake's nixConfig

## Design

- **`flake.nix`:** delete the `nixConfig` block (lines 4–14) and its `# Why:` pointer. Leave a one-line comment in its place saying why there is none, so the block is not re-added by reflex: `# No nixConfig: the daemon drops its keys for untrusted users, so it only warned (#2090).`
- **`docs/internals/flake.md`:** delete the section *For the person who has never seen this repository and types* (anchor `for-the-person-who-has-never-seen-this-repository-`) and its code block. Nothing else points at it.
- The CI explanation in `docs/internals/workflows.md` and `.github/actions/setup-nix/action.yml` already states the mechanism. Its `accept-flake-config = true` becomes inert and stays, because workflow files are a CI-gate change (§11).

## Alternatives rejected

- **Add the owner to `trusted-users`:** that is effectively root, and the owner's configuration deliberately keeps `root` only, with a check on it. The owner chose against it.
- **Keep `extra-substituters`, drop only the keys:** a cache without a trusted key is refused (`require-sigs`), so this gives the warning about untrusted substituters and no download.
- **Silence warnings with `--quiet --quiet` in `.envrc`:** this also hides real evaluation warnings.

## Risks

- A trusted or single-user stranger's first `nix run …#try` no longer offers the caches. `#try`'s dry-run already detects an uncached image and falls back to the release download (flake.md). The page will not mention `--option`: nixConfig never reached untrusted users, so nothing documented changes for them.
- Removing a section could break a `# Why:` pointer elsewhere. `checks.why-pointers` verifies that.

## Verification

- **Before:** in this worktree, `nix eval --raw .#packages.x86_64-linux.omarchy.version` under a throwaway `XDG_DATA_HOME` prints the two `ignoring untrusted flake configuration` warnings.
- **After:** the same command prints none.
- `checks.why-pointers` and `checks.cache-keys` pass, and so does every `generated-checks.sh` target (cheap tier).
- `nix fmt -- --ci`, statix and deadnix are clean.
