---
status: approved
issue: 2080
intent: intent/2026-12-03-2080-install-proof-paths.md
---

# Spec: Reuse exact install proof paths

## Design

The existing `install` job in `.github/workflows/install-check.yml` resolves,
builds, publishes, and checks the same three results from its trusted checkout.
Keep the following literal selectors in executable workflow lines that supply
the resolution step, where `build.yml`'s coverage guard can see them.

- `.#checks.x86_64-linux.install`
- `.#checks.x86_64-linux.free-space`
- `.#checks.x86_64-linux.installer-refusal`

Resolve all three in one Nix evaluation. The result is a map keyed by check
name, with a `drvPath` and an `output` per entry. Set `output = d.outPath` in
the Nix projection. On Nix 2.35.6, a record containing `outPath` serializes as
the output path string even when the record also contains `drvPath`. The
`output` key preserves both fields. Require the three expected keys and
distinct, valid store derivation and output paths before building.

Build the three resolved `drvPath^out` targets in one `nix build --json`
invocation. Keep the existing parallelism, substituter, build logs, and host
sampler. Redirect Nix stdout to a job-local file inside the sampled command
because the sampler merges stdout and stderr. Keep the outputs rooted through
publication with a job-local output-link prefix. The build command's exit
status is authoritative, including when Nix has emitted JSON or a partial
result exists. A failed gate, failed target resolution, or failed build fails
the required job. The relevant-fork refusal and irrelevant-change success
keep their existing behavior and never reach publication.

After a successful build, require exactly one result for each expected
`drvPath` and compare its `outputs.out` to the map's `output`. Check the complete
relation before exposing any proof to consumers. Successful build JSON on
local Nix 2.35.6 contains `drvPath` and `outputs` keyed by output name.
Derivation identity provides the join even if result order varies. The
out-link prefix serves as a GC root. [Nix build implementation](https://github.com/NixOS/nix/blob/2.35.6/src/nix/build.cc), [Nix build manual](https://nix.dev/manual/nix/2.35/command-ref/new-cli/nix3-build.html)

Pass the validated `name=path` entries to `cachix-push.sh --proof`, which
already checks local store presence, closure size of one path, and the
existing NAR size limit. Read back each of those exact paths directly from
`nixarchy.cachix.org/<store-hash>.narinfo` using the pinned curl, preserving
HTTP 200 as the cache-presence signal and avoiding Nix's cached misses. A
per-request curl time bound may keep the same readback step moving after a
transport failure. Record the affected check and the error in the job log and
summary. Missing, malformed, or mismatched build evidence produces a warning
and suppresses publication and readback. Missing credentials, upload failure,
and readback errors are loud and nonfatal after a successful build. Preserve
readback attempts for all validated paths even if an upload or another
readback fails. The optional timing report can use the recorded install
derivation with `nix log`; failure diagnostics keep working when the build
fails before evidence is available.

The workflow keeps the build, publication, and readback in the existing
trusted job. Use the existing Nix, jq, Cachix, and curl tooling. Queue limits,
permissions, branch rules, and host capacities are separate work.

## Alternatives rejected

- Build JSON alone supplies store paths and derivation identities but gives
  no trusted mapping to the three flake check names. The named evaluation
  supplies that mapping and lets the build use the exact targets directly.
- Inferring identity from `result`, `result-1`, and `result-2` would make
  proof depend on link numbering. The current manual describes indexed
  links, but the install job's numbering has not been verified. This design
  uses the links for retention and the derivation paths for identity.

## Risks

- A result schema or output-name change on the runner can disable proof
  publication. Warnings identify rejected evidence, and the three-target
  build retains its own result.
- Moving path resolution into the build step can make the proof step appear
  faster even if the job takes equally long. Measure proof and total job
  wall time together.

## Verification

- Run the existing workflow coverage and condition guard. Confirm that the
  required job succeeds for an irrelevant change, refuses a relevant fork,
  and fails on gate failure or any of the three build failures. Exercise the
  sampler with a child that emits partial JSON and exits nonzero. The job
  must fail, and neither proof command may run.
- On the trusted runner, compare the named evaluation with the independently
  resolved output of each literal selector on the same checkout. Compare all
  three `drvPath` and `outputs.out` pairs from the real build with that map.
  Record the exact paths passed to Cachix and the direct narinfo responses for
  the same paths. Verify the existing single-path closure and size checks,
  and confirm the normal run resolves the map once, builds once, and performs
  zero check evaluations in the proof step.
- Use Bash fixtures that fail with the relevant guard removed and pass with
  it restored. Cover missing or malformed evidence, missing or extra records,
  duplicate derivations, null outputs, swapped outputs, an evaluation record
  collapsed to a string, and an unexpected derivation with a valid-looking
  store path. Accept a shuffled valid result.
  In every rejected case after successful build, require a warning and zero
  publication or readback calls. Cover no token, a nonzero push, a push that
  exits zero followed by a 404, and a readback timeout. Require a visible
  diagnostic and a successful build verdict in those cache cases.
- Use GitHub Actions step and job timestamps for ten comparable successful
  trusted self-hosted installs before and ten after. Match runner pool, event
  type, and build/cache warmth as closely as possible. Count runs that
  checked all three proofs, excluding skips and cache error cases from the
  timing sample while reporting their outcomes. Record run links and proof
  and job elapsed times, excluding queue time. The updated proof-step median
  must be below 120 seconds and the median total self-hosted install-job time
  must improve over the baseline.
