---
status: approved
issue: 1962
intent: intent/2026-12-02-1962-review-backward-app-bump.md
---

# Spec: Report an app bump only when the upstream version is newer

## Design

Change the watched-app loop in `pkgs/review.sh`. Keep `latest_tag`’s existing candidate selection. It reads the latest published release first and falls back to the first version-shaped tag when the release request fails. Keep the original tag for GitHub lookups and strip its optional leading `v` for version comparison and display.

| Evidence | App review row |
|---|---|
| Candidate matches the pin | `ok` |
| Eligible candidate is newer than the pin | Existing `bump <file>` finding |
| Candidate is older and the package’s pinned tag is verified ahead of it | `ok`, showing both versions and identifying the pin as ahead |
| Resolver returns no candidate | Existing `?` and `cannot reach GitHub` finding |
| Versions cannot be ordered or the apparently newer pin cannot be verified | A finding identifying the comparison as indeterminate |

Reuse the review’s version-aware ordering and its existing GitHub compare convention. For an apparently older candidate, compare `candidate...pinned-tag`. An `ahead` status means the pin contains commits beyond the candidate. Use the package’s upstream tag spelling for the lookup. A missing ref, failed request or diverged history leaves the ordering unverified.

For Local AI, the expected row shows pin `0.20.4`, published release `0.20.3`, and `ok`. The supplied upstream evidence places `v0.20.4` at `a9bcccf1`, two commits ahead of `v0.20.3`. Keep `pkgs/apps/omarchy-local-ai.nix` at `0.20.4` and leave future package selection to its existing `nix-update --flake omarchy-local-ai` updater.

## Alternatives rejected

Selecting the highest tag across all apps would change release eligibility for projects that publish releases. Downgrading Local AI or special-casing its name would leave the incorrect inequality test in place for the next app.

## Risks

A lexical comparison misorders versions such as `0.20.10` and `0.20.4`. Treating a failed tag lookup as evidence that the pin is ahead would hide an invalid pin. Limit the additional GitHub lookup to the apparent backward-bump case and preserve a visible finding when it fails.

## Verification

1. Extend `tests/review-pins.nix` with an offline fixture exercising the production app-row path. Supply pin `0.20.4`, release `v0.20.3` and a stubbed `v0.20.3...v0.20.4` response reporting `ahead` by two. With the original inequality in place, capture the failure showing `bump pkgs/apps/omarchy-local-ai.nix` where the fixture expects `ok`.
2. Run `nix build -L .#checks.x86_64-linux.review-pins` with the fix. Require the Local AI row to pass. Check an exact match, a genuinely newer eligible `v0.20.10`, the existing tag fallback, an empty upstream answer and a failed comparison. Assert the row and its finding status so that suppressing the row cannot pass.
3. Record `7b575cd9` as the baseline. Its main CI build and installer passed, with installer run `46842628511`. Review run `46849185835` reported only the backward Local AI bump.
4. After merge, record the full `main` SHA and its successful CI build and installer run. Run `review.yml` on `main` and verify its `headSha` matches that same SHA. Record the review run and inspect its table and finding count. The acceptance evidence is a visible, correct Local AI row and zero remaining findings. Let the existing `--report` path close #1962 only on that clean result.
