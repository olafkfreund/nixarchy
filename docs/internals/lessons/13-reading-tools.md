# §13. Reading what a tool is actually telling you: history and cases

Moved verbatim from the root [`AGENTS.md`](../../../AGENTS.md) (#2302). The rule
itself stays in the root's §13, in a line or two; this page keeps the
incidents, measurements and reasoning behind it. Section references below
("§N", "above", "this file") are to the root as it stood when the text
was written.

## 13. Reading what a tool is actually telling you

Four of the hours lost on 2026-09-19 went to answers that looked like one
thing and meant another. None of them was a bug in this repo.

- **A 522 from the cache means "ask somewhere else", not "the entry is
  broken".** `nixarchy.cachix.org/<hash>.narinfo` hung for 39 s and returned
  HTTP 522 for a path that was simply **not there**: the authenticated API
  (`app.cachix.org/api/v1/cache/nixarchy/<hash>.narinfo`) answered 404 in
  0.2 s. nix treats the 522 as fatal after five retries, so `system` and
  `omarchy` failed on every PR whose closure contained that path, and it read
  as a broken cache entry. The public URL cannot tell missing from broken; the
  API can. A push does not necessarily clear it either — the entry was served
  by the API immediately and still 522'd publicly for a while. (#767, #788)
- **`cancelled` on an install job has a third cause.** §6 names timeout and
  eviction. The eviction case is the common one when several PRs are open at
  once: the annotation says *"Canceling since a higher priority waiting request
  for nixarchy-install-vm-N exists"*. Two operational rules follow. A draft PR,
  or one blocked on another repo, should not hold an install slot — cancel its
  run. And after a merge, cancel the runs on superseded commits, so the only
  install in flight is the newest `main`, which contains everything anyway.
- **A glob over artifact filenames matches the date, not just the issue.**
  `spec/*-18-*.md` matches `2026-09-18-13-refusals-in-log.md` as happily as
  `2026-09-19-18-nixarchy-packaging.md`, and `head -1` picks the older one. An
  approval script built that way flipped `status:` in the wrong file, reported
  success, and left the real spec a draft. Name artifact files in full when
  approving them, and check afterwards that the commit touched the file you
  meant: `git log -1 --name-only`.
- **An eval error kills the whole batch, so a green sibling proves nothing.**
  `nix build .#checks.x86_64-linux.{a,b,c}` aborts on the first evaluation
  failure, and the others report *"has no built result here; no proof
  pushed"*. Those checks did not pass; they never ran. When a PR is merged on
  the strength of "only one check failed", say which checks were never
  reached, and let `main`'s own run be their first.
- **A field a tool renders as EMPTY cannot survive `read` with a whitespace
  IFS, and the branch written for it then never runs.** Two facts have to line
  up, which is why this survived a check with seven cases. `gh`'s `--jq` renders
  a null `conclusion` as nothing at all, not the literal `null` -- so a run in
  flight arrives as `"<TAB><createdAt>"`. And tab is IFS *whitespace*, which
  `read` strips from the front, shifting every field left: the timestamp landed
  in `$conclusion`, `$when` came back empty, and the review reported a workflow
  running right then as *"no runs at all -- is the workflow disabled?"* (#1010).
  `conclusion=${line%%$'\t'*}` keeps the empty field; `read` cannot. So: when a
  field may legitimately be empty, split by expansion, and never let the first
  column be the optional one. The check that missed it had cases for `""`,
  `"null<TAB>null"`, success, stale, failure and unreadable -- **every one with a
  non-empty first field**, so not one could vary the thing that breaks (§3).
- **A slowdown that lands with a merge may have landed with a TOOL.** Two
  runs after #1149 timed out `system`, and the pin it carried was the obvious
  suspect. It was innocent: `checks.options` had gone from 3:42 to 21:58
  because `nix-installer-action@main` fetches the newest installer on every
  run, and v3.23.0 had shipped forty minutes earlier. Same live heap, ~800
  collections instead of ~14. The tell was a run whose live heap was *larger*
  and still fast. When a timing changes, diff the toolchain lines of a fast
  and a slow log (`grep -o 'nix-installer v[0-9.]*'`) before the code (#1150).
- **`2>/dev/null` does not make a tool's stdout machine-readable.**
  Quickshell 0.3.2 prints Qt's "locale is not UTF-8" warning on **stdout**,
  ahead of `qs list --json` and of every `qs ipc` reply. A build sandbox and
  `su user -c` both run in the C locale, so the shell resolver fed that
  warning to `jq`, and the nixpkgs bump in #1257 went red in three checks that
  had nothing to do with the bump's app list. Give a parsed call its own
  `LC_ALL=C.UTF-8` rather than exporting it for a whole check: the check must
  still run the product in the locale a user's script would have.
- **A substituter in `nix.conf` is not a substituter nix asks.** CI listed
  hyprland.cachix.org with the right key, and a comment in `build.yml` said
  Hyprland substituted from it. It never had: `cachix use`, run by
  cachix-action after `setup-nix`, writes a full `substituters =` line into
  the user's `nix.conf`, and the daemon lets that replace the system list.
  Nothing failed while our cache held the same Hyprland; the first Hyprland
  bump compiled it from source and timed out `system` twice (#1294). The
  measurement is the run log, not the config:
  `grep -oE "from 'https://[^']*'" | sort | uniq -c` counts downloads per
  cache, and a cache at zero is a cache nobody asked.
- **A workflow run named in an issue can 404, so the digest in the issue is
  the evidence.** The owner deletes failed runs from the Actions view by hand, so
  a missing run means nothing, and `gh run list` showing no failures is not
  evidence that nothing failed (#1602).
  `edge-report.sh` puts the bounded `failure-digest.sh` excerpt in the issue
  body or comment so the failure reason survives when the run link is dead.
- **A keymap source file is not what the kernel loads.** kbd's `et.map` names
  `dead_caron` on the grave key, matching XKB's `ee`, so reading the `.map`
  file says Estonian has no dead-key mismatch. `loadkeys --unicode --mktable`
  compiles `dead_caron` into the `dead_circumflex` slot (`0xf102`), which is
  what the kernel actually runs — so pressing that key then `e` produces `ê` on
  the console and `ě` under XKB (#1619). Compare the compiled table a tool
  hands the kernel, not the source text before compilation.
