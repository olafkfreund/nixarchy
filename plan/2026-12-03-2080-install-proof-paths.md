---
status: approved
issue: 2080
spec: spec/2026-12-03-2080-install-proof-paths.md
coders:
  1: codex # Keep the workflow gate and exact derivation handoff intact.
  2: codex # Validate whole-build provenance before any cache operation.
  3: codex # Extend the existing stubbed fixture and exercise the workflow commands.
tiers:
  1: "heavy — changes a required CI job and transfers live derivations across Nix processes."
  2: "heavy — a false proof can cause downstream CI to skip an unproven check."
  3: "standard — deterministic fixture branches with existing lightweight checks."
reviewers:
  - claude (plan) # Review gate behavior, exact provenance and the GC handoff.
  - agy (plan) # Independently review fail-closed behavior and the timing comparison.
  - claude (diff) # Start a fresh reviewer who did not implement the change and has not seen the plan review.
files:
  - .github/workflows/install-check.yml
  - tests/proof-push.nix
  - plan/2026-12-03-2080-install-proof-paths.md
dependencies: []
---

# Plan — Reuse exact install proof paths

The trusted `install` job resolves `install`, `free-space` and
`installer-refusal` together, builds the three exact outputs together, and
publishes and probes only the complete set proven by that build. A failed
gate, resolution or build fails the required job. After a successful build,
unusable proof evidence suppresses cache operations and cache errors are
visible and nonfatal. The design is approved at `d4c43a55`. Implementation
starts after plan approval.

## Steps

1. **Resolve, retain and build exact targets** in
   `.github/workflows/install-check.yml:418` and `:504`.

   - Keep the existing trusted relevant guard, implicit success gating, failed
     gate step, relevant-fork refusal, and irrelevant-change success. Keep
     checkout, the source/input root, host checks, runner placement, queue
     and timeout, triggers, permissions and branch rules. Retain these exact
     literals as arguments in executable YAML that supplies the resolver:
     `.#checks.x86_64-linux.install`, `.#checks.x86_64-linux.free-space`
     and `.#checks.x86_64-linux.installer-refusal`. Keep these three literals
     only in the resolver's argument list within this workflow. Pass the
     selector array into one evaluation against the current trusted checkout. Evaluate
     `.#checks.x86_64-linux` with a projection over only those names, deriving
     the names from the supplied selectors. Every value is
     `{ drvPath = d.drvPath; output = d.outPath; }`. Nix 2.35.6 treats
     `outPath` in the projected record specially and can collapse it to a string.
   - Keep evaluator JSON in a small store manifest. Use one writable
     `nix eval --raw` whose projection returns the path of a
     `builtins.toFile` containing the named JSON map. Give that file opaque
     Nix string references to all three `.drv` files with
     `builtins.unsafeDiscardOutputDependency` on the derivation paths.
     Use `builtins.unsafeDiscardStringContext` on the JSON payload, then
     `builtins.appendContext` with the context of the concatenated opaque
     drvPath strings. This keeps the body pure JSON and avoids a dependency
     on unbuilt outputs. Require `nix-store --query --references` on the
     rooted manifest to return exactly the map's three derivations.
     Root the plain manifest with
     `nix-store --option substitute false --add-root "$dir/resolved-root" --realise "$manifest"`
     after checking that the evaluator returned a canonical manifest store path.
     This uses the existing source-root command pattern and requires no
     extra target build. Rooting the checkout and inputs alone leaves their
     referrers collectible.
     [Nix string context implementation](https://github.com/NixOS/nix/blob/2.35.6/src/libexpr/primops/context.cc)
     [Nix store realization implementation](https://github.com/NixOS/nix/blob/2.35.6/src/nix/nix-store/nix-store.cc)
   - Make a fresh private directory directly under the canonical
     `RUNNER_TEMP` path in the trusted build step and pass that path to
     later steps via `GITHUB_ENV`. Accept the
     manifest only after the daemon reports the job's registered root and
     confirms the manifest and all three derivations are valid. Use the
     `root-flake.sh` post-registration checks as the pattern. GC can win
     between evaluation and registration, including with a dangling link
     that appeared to succeed. On a confirmed disappearance in that window,
     clear only this job's failed root/link state and retry resolution once
     on the same checkout with `--no-eval-cache`. Other failures, or a second
     loss, fail resolution with a diagnostic. Once verified, keep the root
     through the build and later consumers. Supply jq through the existing
     pinned `nix shell --inputs-from . nixpkgs#jq` pattern. Capture Nix and
     jq exit statuses before consuming stdout. Require exactly one JSON
     object with exactly the three expected
     names and object-valued rows. Require canonical store paths with a
     32-character Nix base32 hash and a valid basename, a `.drv` suffix for
     the three derivations, a non-derivation path for each output, and unique
     derivations and unique output paths. Do not start building on any
     resolution or validation failure.
   - Array-expand the three quoted `drvPath^out` arguments into one
     `nix build --json --out-link "$dir/result"` using the existing
     `--print-build-logs`, `--max-jobs 3`, substituter and trusted key, and
     `vm-host-sample.sh --quiet 1200 --label install-check`. Redirect Nix
     stdout to the job-local build JSON **inside** the sampler child
     (quoted `bash -c` with path and argv passed positionally and `exec`
     of Nix). The sampler
     must still see build stderr and keep its timestamped diagnostics.
     Preserve the child exit status across the sampler and treat it as
     authoritative even if JSON or links appeared. Keep the out-link prefix
     and all its links through proof/readback. Link numbering has no role
     in check identity.
   - After timing and failure classification, use the existing
     `always() && needs.gate.outputs.relevant == 'true' && needs.gate.outputs.fork != 'true'`
     condition for best-effort cleanup. Delete only the validated directory
     created by this job, with an unset-path guard and a check that it is a
     real, non-symlink directory directly under `RUNNER_TEMP` with the job's
     expected prefix. A cancelled job can be interrupted before cleanup;
     runner temp cleanup expires the indirect roots when it removes their
     targets. Fresh directories prevent retries from reading stale evidence.
   - **Check.** Run the existing `build.yml:395` coverage and condition
     guard with the real selector lines and `actionlint`. In a disposable
     copy, remove each selector from the resolver in turn. Require the
     coverage guard to reject each break, including `install` when the
     only other literal matches are in nightly. Restore each line and
     rerun the guard. With stubs, simulate invalid map,
     disappearing derivation, dangling root, and persistent root failure.
     Require one recovery with the same selector set and a required-job
     failure for persistent loss. Separately record a one-off Nix 2.35.6
     trial with toy derivations, a disposable local store with its own state
     and temp directory, and no shared-store GC. Demonstrate that a GC
     before registration causes safe recovery, that the manifest root
     retains the exact three derivations and inputs, and that the out-links
     hold the built outputs until cleanup. Use stubbed target failures to
     prove status propagation.

2. **Validate and reuse proof paths** in
   `.github/workflows/install-check.yml:540–643`.

   - Keep the proof step name and its existing trusted condition with
     implicit success gating. Before exposing any entries, validate a
     single JSON array with exactly three records, exactly one for each
     expected `drvPath`. Join by full derivation path, independent of order,
     and require every `outputs.out` to equal the corresponding map
     `output`. Recheck the named map at consumption. Missing files,
     malformed JSON, duplicates, extras, mismatches and missing or null
     fields warn in the log and summary and produce zero pushes and zero
     readbacks. Check that the daemon's registered roots for this job's
     out-link prefix cover the three validated output paths as a set.
     Missing or incorrect retention also warns and suppresses cache
     operations. Complete validation before handing off any
     `name=/nix/store/…` entry. Capture parser status before splitting
     output into an array.
   - Pass the validated entries to the existing pinned Cachix and jq tooling
     and `cachix-push.sh --proof` exact-path mode. Keep its local presence,
     single-path closure and NAR size checks. Report missing credentials
     for the three affected names, skip upload in that case, and still
     attempt their readbacks. On a nonzero upload, keep the helper's
     per-check diagnostics in the log and surface the affected checks and
     error in the summary. If summarizing helper output, copy only the
     known per-check diagnostics, with a batch diagnostic naming the
     affected set if the tooling fails before the helper starts.
   - For all validated entries, request
     `https://nixarchy.cachix.org/<store-hash>.narinfo` with curl pinned
     through `--inputs-from .`. Use a finite total timeout per request
     (for example 15 seconds), capture the transport exit status separately
     from the HTTP code, and count only a successful transport with HTTP 200
     as cache presence. Record each check and exact response in the log and
     name each error in both log and summary. Continue through all three
     paths after any upload or readback failure. No per-check evaluation in
     proof or readback. Cache and evidence warnings leave the successful
     build verdict intact.
   - Use the recorded install drvPath for optional `nix log` timing, with
     a graceful missing-timing message. Check bare drvPath logging with the
     runner's Nix on the trusted validation run. Use validated mapped
     drvPaths when available for failure classification even if build JSON
     is missing. Retain the selector-based diagnostic fallback if resolution
     yielded no usable map, constructing selectors from the check names so
     the fallback cannot satisfy the literal-selector coverage guard.
     Preserve the existing assertion, deadline, cancellation and generic
     failure classes. Run diagnostics before deleting roots.
   - **Check.** The existing proof helper fixture confirms exact-path mode
     bypasses eval and keeps its closure and size limits. Step 3 adds
     whole-relation and cache error cases. Prove red by removing output
     equality in an isolated copy, then green by restoring it.

3. **Exercise the actual workflow under Bash** in `tests/proof-push.nix:20`
   and its existing exact-path fixture at `:184`.

   - Reuse its Nix/Cachix stubs, call log and existing registered
     `checks.proof-push`. Feed the actual YAML run bodies into the Bash
     harness, using an existing test extraction pattern or a bounded
     extraction by step name that fails if an expected body is absent.
     `tests/root-flake.nix:90` already parses workflow YAML with PyYAML.
     Reuse the real sampler with the quiet-mode patterns from
     `tests/vm-host-sample.nix` and add curl/root responses to the stubs.
     Isolate temp files, summary, environment and credential config.
     Use distinct valid store-path-shaped fixtures for all three names.
   - Assert a valid shuffled array publishes the exact three pairs and
     probes exactly their hashes. Check that sampler log output and child
     stderr stay out of the JSON file. Exercise partial JSON with a
     nonzero exit, and each named target failing with otherwise plausible
     evidence. The build stage fails and neither proof command runs.
     Exercise invalid resolution and the root cases from step 1 and
     cleanup of job-owned state only. Use the real YAML for selector and
     condition assertions. Keep GitHub's job scheduling semantics out of
     the Bash fixture and verify actual conclusions as described under Tests.
   - Cover absent/malformed evidence, missing/extra records, duplicate
     derivations, null output, swapped outputs, a collapsed evaluation
     record, an unexpected derivation with a valid-looking path, and a
     missing or wrong output root. For
     unusable evidence after a successful build, assert a warning plus zero
     upload and readback calls. A collapsed record at initial resolution
     also fails the build step before any target build. Cover no token,
     nonzero push, successful push followed by 404, and curl timeout.
     Assert visible check-specific diagnostics, all three readback attempts
     and a successful job verdict for the cache cases. Exercise the helper
     with a missing local result, multi-path closure and oversized NAR to
     demonstrate those paths are not uploaded.
   - **Check.** Run `bash -n`, ShellCheck on extracted bodies, and
     `checks.proof-push` plus the existing `checks.vm-host-sample` and
     `checks.root-flake` at the cheap tier, one at a time under the repo
     build lock. In isolated fixture copies, make the intended mutations
     land and show red for accepting swapped outputs, trusting a failed
     child's JSON, bypassing root verification and stopping after the
     first cache error. Restore each guard and capture green. Keep the
     red commands and output in the PR and plan evidence. No negative
     trial uses live credentials, uploads to Cachix, triggers a VM, or
     collects the shared runner store.

## Post-merge

- Take ten comparable successful trusted self-hosted installs from ordinary
  main-push runs at distinct commits after the human merge. Compare them to
  ten historical runs from the same runner pool and event type with similar
  build/cache warmth. Keep all required checks enabled and confirm all three
  proofs were exercised. Same-SHA reruns can hit existing check outputs.
  List run links, runner, event and warmth, proof-step elapsed and total job
  elapsed (from start to finish, excluding queue time). Exclude skips and
  cache error outcomes from the comparable sample and report them
  separately. Include the time of any GC retry in an otherwise comparable
  run. Accept a proof median **under 120 seconds** and a **lower total
  install-job median** than the baseline. If either misses, present the
  resolution/build/proof breakdown and prepare the rollback PR for human
  review.

## Tests

- During implementation, run the real workflow coverage and condition check
  from `build.yml` with its normal generated check list. Confirm all three
  literals are on active lines in the relevant trusted path and no trigger
  filter or condition exception was added. Compare the scheduling and early
  verdict steps against the base, including their conditions and commands.
  Confirm irrelevant-change success, relevant-fork refusal and failed-gate
  failure from Actions job conclusions and step logs (`gh run view --json jobs`
  and the relevant job log). For identical pre-existing branches, use the
  recorded historical runs (including the failed-gate measurements in
  #1134/#1144) and cite the unchanged conditions and bodies from the diff.
  Verify each case kept the required `install` context and reached no
  publication. Exercise deliberate failures with stubs.
- Before the human merge, validate one trusted remote PR Actions run on p620.
  On that exact clean checkout, independently evaluate each literal
  selector for `drvPath` and `output`, compare all pairs with the named map,
  and compare all three real build rows with the same map. Record the
  exact `name=path` entries passed to Cachix, helper checks and corresponding
  direct narinfo responses. Keep independent comparison evaluations
  outside measured workflow runs. Confirm in the normal job one named
  evaluation, one three-target build, zero check evaluations during proof,
  and three readbacks. Check the manifest references and actual root/link
  lifetime with the runner's Nix and store.
- The supplied baseline probe on clean `d4f3543f` main on p620 evaluated
  the exact named JSON map in **2m33s** and found the expected three unique
  derivation/output pairs. Treat that as a single evaluation measurement.
  Compare combined resolution, root setup and build overhead against the
  repeated evaluation removed from the old path. Collect the ten historical
  main-push samples before merge using Actions step and job timestamps and
  the criteria under Post-merge. Use the same timestamps for the new runs.
- Link intent, spec and plan in the PR. Record the cheap red/green results,
  runtime evidence and review triage. The fresh Claude diff reviewer gets
  the plan, the scoped diff and the reviewer contract. Recheck the required
  checks on the current base. The human merges the workflow change.

## Rollback

If provenance, gate behavior or the post-merge timing target fails, revert
the implementation commit(s) through a human-merged PR to restore the
previous selector-based build, proof and diagnostics. Verify the
coverage and condition guard and all required checks on the revert.
Only job-scoped temp data and indirect roots need ordinary runner cleanup.
Existing published proofs are addressed by their exact store paths.

## Deviations

None.

## Evidence

- 1: `nix eval --json .#checks.x86_64-linux --apply …` → clean `d4f3543f` resolved all three distinct derivation/output pairs in 2m33s. A disposable rooted manifest retained exactly those three derivation paths and referenced no outputs.
- 1: `actionlint .github/workflows/install-check.yml` → passed on the integrated workflow. The resolver worker also exercised per-selector coverage removal in scratch copies before integration.
- 2: `nix log /nix/store/<check>.drv` → the reviewer confirmed the local Nix daemon returns logs for a bare derivation path. The trusted runner check remains pending.
- 3: `nix build --no-link .#checks.x86_64-linux.proof-push .#checks.x86_64-linux.vm-host-sample .#checks.x86_64-linux.root-flake` → all three passed at `5e486634`.
- 3 red: `nix build --no-link -L .#checks.x86_64-linux.proof-push` → isolated mutations rejected accepted swapped outputs, a failed child that returned status zero, and missing output roots. For a premature exit on an HTTP 404, the fixture failed after one readback. The restored fixture passed.
- 3: `GitHub Actions main-push baseline, Dec 1–3 (10 jobs)` → median build 688.5 s, proof publication and readback 362.5 s, total install job 1070.5 s excluding queue. All three cache readbacks returned HTTP 200 on every included job.

The trusted remote run and post-merge timing benchmark are pending. The
original workflow uses a public substituter in the build step to avoid the
cache action's automatic post-job store push. The proof publishing step
keeps its nonfatal diagnostic because Cachix can exit zero on a rejected
token. The self-hosted runner shell uses pinned curl to probe the three
exact paths directly.

## Review triage

- claude-plan r1: 7 findings
- claude-plan r1 F1 [blocker] Diagnostic literals could satisfy the static coverage guard => fixed (steps 1–2 require the resolver as the only literal source in the install workflow and three removal proofs)
- claude-plan r1 F2 [blocker] Same-SHA reruns and an unspecified merge gate made the timing sample ambiguous => fixed (Tests uses distinct ordinary main pushes after a pre-merge trusted validation run and specifies the rollback PR)
- claude-plan r1 F3 [blocker] Bash fixtures cannot verify GitHub job conclusions => fixed (step 3 and Tests use Actions conclusions and byte-identical gate checks)
- claude-plan r1 F4 [blocker] The isolated root trial had unclear scope => fixed (step 1 makes the trial one-off evidence and keeps fixture stubs in regression coverage)
- claude-plan r1 F5 The self-hosted resolver needs a pinned source of jq => fixed (step 1 names the pinned shell)
- claude-plan r1 F6 A retry could receive an evaluation cache hit after GC => fixed (step 1 bypasses the evaluation cache on the retry and exercises recovery)
- claude-plan r1 F7 Bare drvPath logging was unverified => fixed (step 2 adds a pinned-runner check)
- agy-plan r1: not obtained (timed_out)
- claude-diff r1: 4 findings
- claude-diff r1 F1 Record mutation and coverage evidence => fixed (local evidence above and final additional validation before merge)
- claude-diff r1 F2 Retain the substituter and cache readback reasoning => fixed (workflow comments and Evidence)
- claude-diff r1 F3 Pre-merge Actions and trusted-run timing observations are pending => fixed (kept as explicit pre-merge acceptance, with no live claim)
- claude-diff r1 F4 Squash subject must use the repository's sentence style => fixed (PR title to use a full sentence)
