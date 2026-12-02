---
status: approved
issue: 2024
spec: spec/2026-12-01-2024-readonly-shares.md
coders:
  1: codex # the refused-path rule: small, security-critical, with its test table
  2: coder # the shared guest mount unit and the disposable slots: declarative plus one script
  3: codex # the CLI: parsing, fd-bound launch-time check, daemon lifecycle: tricky shell
  4: coder # the permanent-machine module: options, mapping, manifest, ExecStartPre, assertions
  5: coder # the checks: mutations, template check, both boot tests
  6: coder # skills, manual, upgrade note, readme counts
reviewers:
  - codex # plan review: every spec decision and amendment carried over (done; see the review log)
  - claude # diff review of steps 1 and 3 (Codex implemented them): a fresh Opus agent
  - codex # diff review of steps 2, 4, 5 and 6 (the coder implemented them)
files:
  - data/microvm-refused-shares.nix
  - lib/microvm-refused-shares.nix
  - modules/microvm/work-mounts.nix
  - modules/microvm/work-slots.nix
  - flake.nix
  - pkgs/microvm.nix
  - modules/services/microvm.nix
  - tests/microvm-refused-shares.nix
  - tests/microvm-mutations.sh
  - tests/microvm-template.nix
  - tests/microvm-boot.nix
  - tests/microvm-work-slots.nix
  - pkgs/omarchy/skills/ai-mirror/SKILL.md
  - pkgs/omarchy/skills/microvm-sandbox/SKILL.md
  - pkgs/omarchy/skills/nixos/SKILL.md
  - tests/microvm-mount-order.nix
  - docs/manual/sandboxes.md
  - plan/2026-12-01-2024-readonly-shares.md
dependencies: []
---

# Plan: host folders in a MicroVM, read-only by default

Covers #2024 (disposable VMs) and #2025 (permanent machines).

- **Branch:** `feat/2024-readonly-shares`, from `origin/main` at `0ca0e8ad`.
  Line numbers below are on that tree.
- **Commits:** one per step, each citing its step, for example
  `feat: one refused-share rule for the CLI and the module (#2024, step 1)`.
- **The PR** closes #2024 and #2025.

This plan is self-contained. It carries the spec and its 2026-12-01
amendment.

## Approved decisions, carried over

**From the intent (owner, 2026-12-01)**

1. **Existing permanent machines' shares turn read-only on upgrade.**
   `readOnly` defaults to `true`, with an upgrade note in the manual.
2. **A disposable VM has four fixed slots,** `work0` to `work3`.
3. **Upper layers are tmpfs,** lost at shutdown.
4. **The whole of `$HOME` is refused,** even read-only.

**From the spec**

5. **Disposable slots are virtiofs.** Each slot has:
   - `tag = "workN"`;
   - a relative `socket = "workN.sock"`, in the VM's directory;
   - `mountPoint = "/mnt/.work/N"`.

   They are added **only** to the disposable runners, at `flake.nix:1783`
   (`"microvm-${name}" = mkMicrovm [ ];`) and its `-tcg` twin at `:1784`.
   They are never added to `modules/microvm/guest.nix`, which permanent
   machines also use.
6. **CLI `create <name> --share <host>:<guest>[:ro|:rw]`.**
   - It can be given at most four times, and the mode defaults to `ro`.
   - **The host path:** it may start with `~/`. It must exist and be a
     directory, and it must contain no tab or newline. It is resolved with
     `realpath -e`.
   - **The guest path:** it is absolute, made only of `[A-Za-z0-9._/-]`,
     and has no `..` component. It must not be `/`, and must not be under
     `/nix`, `/mnt/host`, `/mnt/.work`, `/mnt/.share`, `/proc`, `/sys`,
     `/dev`, `/run` or `/etc`.
   - A share the refused rule matches is refused (decision 9).
   - A name over 40 characters is refused, which keeps socket paths under
     100 bytes.
7. **Disposable storage and launch** (amendments 3 and 4):
   - The host-only `<dir>/work` holds one line per share:
     `<slot>\t<host-realpath>\t<guest-path>\t<mode>`.
   - The guest-visible `<dir>/share/work` holds `<slot> <guest-path> <mode>`.
     It is `rm -f`'d before it is written (#1076).
   - At launch, `exec_vm` works in the VM's directory:
     - it removes stale `workN.sock` files;
     - for each slot in use, it opens the host directory on a file
       descriptor, checks that the descriptor's real path
       (`realpath /proc/self/fd/N`) equals the stored path and passes the
       rule, and passes `--shared-dir=/proc/self/fd/N` to virtiofsd;
     - an unused slot serves `<dir>/work-empty`, always read-only;
     - each virtiofsd runs as the user with
       `--socket-path=workN.sock --sandbox=namespace`, plus `--readonly`
       unless the slot is `rw`, and with the lock fd closed (`9>&-`);
     - it waits up to 5 seconds for each socket.
   - The runner runs as a child, not through `exec`. A trap on EXIT, INT and
     TERM stops every daemon. The shell keeps holding the lock for the
     run's whole life. A failed launch releases the lock, so a retry works.
   - `virtiofsd` is added to `runtimeInputs`.
   - A VM with no `work` file launches as before.
8. **Permanent machines** (amendment 1, the owner's decision):
   - `shares.*.readOnly` is a bool, default `true`;
   - each share maps to `proto = "virtiofs"`, `readOnly`, and
     `mountPoint = "/mnt/.share/${tag}"`;
   - **upstream's root-run `microvm-virtiofsd@` serves them unchanged.** No
     `User =` drop-in. Root reads a `0700` home without loosening it, and
     `--readonly` enforces read-only;
   - an `ExecStartPre` drop-in on `microvm-virtiofsd@<name>` resolves each
     source and applies the rule before the daemon starts;
   - an evaluation-time assertion applies the rule to each source as
     written;
   - a `tag` must match `[A-Za-z0-9_-]+`, be unique, and not be `ro-store`,
     `hostdir` or `work0` to `work3`.
9. **One refused rule** (amendment 2).
   - **Static data,** in `data/microvm-refused-shares.nix`:

     ```nix
     { home = [ "" ".ssh" ".gnupg" ".config/op" ".password-store" ];
       absolute = [ "/run/agenix" "/etc/ssh" "/root" ]; }
     ```

   - **Dynamic entries:** the VMs' state root. For disposable VMs that is
     the CLI's `$stateDir`; for permanent machines it is `microvm.stateDir`.
   - **The rule:** a source is refused when it **is** an entry, **is inside**
     one, or **contains** one. The one exception is the home itself (`""`),
     which is refused only as an exact match, so `~/src` is allowed.
   - **Homes:** the home entries apply to the owner. When the module's
     `user` is null, they apply to every normal user's home.
10. **One mount implementation** (amendment 5).
    - `modules/microvm/work-mounts.nix` defines the oneshot
      `nixarchy-work-mounts`. It reads a manifest of lines
      `<lower> <guest-path> <ro|rw>`.
    - For each entry it:
      - checks the lower is a mountpoint (`mountpoint -q`);
      - re-validates the guest path with decision 6's rule;
      - creates the target and `/run/nixarchy-work/<id>/{upper,work}`;
      - mounts an overlay for `ro`, or a bind mount for `rw`;
      - on a failure, logs it and goes on to the next entry.
    - The unit never fails the boot.
    - **Disposable guests** read the manifest from `/mnt/host/work`, with
      lowers at `/mnt/.work/N`.
    - **Permanent guests** get it at build time, as `/etc/nixarchy/work`,
      with lowers at `/mnt/.share/<tag>`.
    - The unit is ordered `After` the lower mounts, with
      `RequiresMountsFor = [ "/mnt/host" ]` where the manifest comes from
      there.
11. **CLI surface:**
    - `list --json` adds `shares: [{guest, mode, host}]`, or `shares: []`
      for a VM without shares. Fields are only ever added (#762).
    - In `usage()`, only the `create` line changes: it gains
      `[--share host:guest[:ro|:rw]]`.
12. **Skills and docs:**
    - The ai-mirror skill's VM path points at `--share`.
    - The `microvm-sandbox` skill gets a "Sharing folders" section. If #2037
      has landed, that section is added to it; if not, the skill is added as
      a stub.
    - In the manual, the "nothing else" claim is qualified, `--share` and
      the refused list are documented, and an upgrade note is added.
13. **Verification includes the disposable end-to-end boot test**
    (amendment 7).

## Repo traps that apply

- **`pkgs/microvm.nix` is a `writeShellApplication` in a Nix indented
  string.** That means `''${…}`, shellcheck, and `set -euo pipefail`.
- **#1076:** the guest sees only `share/`. Sockets, `work`, `work-empty`
  and `current` are siblings of `share/`, never inside it.
- **#762:** `list --json` only gains fields.
- **Check (h)** (`tests/microvm-template.nix:1066`) matches the help text.
  Touch only the `create` line.
- **`exec ./current/bin/microvm-run`** (`pkgs/microvm.nix:355`) becomes a
  child call. The lock stays on the shell's fd 9 (`take_lock`, `:313-319`).
  `lock_held` and `detach_vm`'s wait loop (`:381-400`) see the same lock.
- **Fake runners in the template check** (`tests/microvm-template.nix:438-442`,
  and others under `bin/microvm-run`) never connect a virtiofs daemon. Stub
  `virtiofsd` in that check, the way it stubs `nix`, `systemd-run` and
  `dtach`, so `exec_vm` does not wait on sockets that never appear.
- **`build_vm` can fall back to GitHub `main`** (`pkgs/microvm.nix:302`).
  The live check must confirm its runner came from this branch.
- **`readme-counts.sh` spells counts as words.** Adding the
  `microvm-sandbox` skill changes the skill count. Teach the script the new
  word, both in its table and in every alternation (AGENTS.md, near "A
  guard can also fail CLOSED").
- **tmpfiles** uses the `09-` prefix for nixarchy's own VM directories
  (`modules/services/microvm.nix:225-253`, #1549). No new state directories
  are needed here.

## Steps

1. **The refused-share rule** (Codex).
   - **`data/microvm-refused-shares.nix`:** the list in decision 9.
   - **`lib/microvm-refused-shares.nix`** takes
     `{ homes, stateRoots }: path: { refused :: bool; reason :: string; }`.
     It works on normalised absolute paths, with exact, inside and contains
     comparisons made on component boundaries (`/home/u` does not contain
     `/home/user`). It is exposed as `self.lib.refusedShare`, next to
     `self.lib.mkMicrovm`.
   - **`tests/microvm-refused-shares.nix`:** a table of
     `{ path; refused; }` cases, run with `homes = [ "/home/u" ]` and
     `stateRoots = [ "/home/u/.local/state/nixarchy/microvm" "/var/lib/microvms" ]`.
     - **Refused:** `/home/u`, `/home/u/.ssh/id`, `/home`, `/`,
       `/run/agenix`, `/run`, `/root`, `/var/lib`,
       `/home/u/.local/state/nixarchy/microvm/x/current`.
     - **Allowed:** `/home/u/src`, `/home/u/.config/nvim`, `/srv/data`, and
       `/home/user`, which is a different home sharing a prefix.

     It is exposed as `checks.<system>.microvm-refused-shares`.
   - **Check:** `nix build .#checks.x86_64-linux.microvm-refused-shares`.
     Prove it is red first: invert one case, the build fails; revert it.

2. **The shared guest mount unit and the disposable slots** (coder).
   - **`modules/microvm/work-mounts.nix`:**
     - an option `nixarchy.workMounts.manifest`, the path the unit reads;
     - the `nixarchy-work-mounts` oneshot from decision 10, a plain-shell
       script with `mountpoint`, `mount -t overlay` and `mount --bind`, and
       `WantedBy = multi-user.target`.
   - **`modules/microvm/work-slots.nix`:**
     - imports `work-mounts.nix`;
     - sets the manifest to `/mnt/host/work`;
     - appends the four shares from decision 5 to `microvm.shares`, using
       `toString n` for each index;
     - points `RequiresMountsFor` at `/mnt/host` and the four
       `/mnt/.work/N`.
   - **`flake.nix:1783-1784`:** use
     `mkMicrovm [ ./modules/microvm/work-slots.nix ]`. The `-tcg` list keeps
     its existing attrset after it.
   - **Check:** `nix build .#microvm-shell`. The runner must have
     `share/microvm/virtiofs/work0/socket` containing `work0.sock`, and the
     same for 1 to 3.

3. **The CLI** (Codex). In `pkgs/microvm.nix`:
   - **`create_vm`** (`:227`):
     - parse `--share` in the existing option loop;
     - validate it per decision 6;
     - apply the rule. The list is interpolated from
       `data/microvm-refused-shares.nix`, and `$stateDir` is added at run
       time. The rule is a shell function on component boundaries, matching
       step 1;
     - refuse a name over 40 characters;
     - write `<dir>/work`.
   - **`exec_vm`** (`:338-356`): implement decision 7. After `cd "$dir"`:
     - remove stale sockets;
     - open each slot's host directory on a file descriptor, then validate
       it;
     - start the daemons with `9>&-`, waiting for the sockets;
     - write `share/work`;
     - run `./current/bin/microvm-run` as a child;
     - the trap stops the daemons;
     - exit with the runner's status.
   - **`list_vms`** (`:188`): add `shares`, built with `jq -R` from
     `<dir>/work`, or `[]` when there is none.
   - **`usage()`:** change only the `create` line.
   - **`runtimeInputs`** (`:86`): add `virtiofsd`.
   - **Check:**
     - `nix build .#nixarchy-vm`, which runs shellcheck;
     - run step 1's table through the shell rule with a loop in
       `tests/microvm-mutations.sh`, using real temporary directories, and
       require the refusal reason, not just a failure. A missing directory
       must not pass as a refusal;
     - `/proc/self/fd/N` as `--shared-dir`: start virtiofsd that way on a
       temporary directory, as tested on p620. If it refuses the path, fall
       back to the real path checked right before the start, and record that
       as a deviation in this plan.

4. **The permanent-machine module** (coder). In
   `modules/services/microvm.nix`:
   - **The `shares` submodule** (`:149-180`):
     - add `readOnly`, a bool defaulting to `true`;
     - constrain `tag` per decision 8.
   - **The mapping at `:276`:** replace `inherit (m) shares;` with the
     decision 8 mapping, appended so guest.nix's two shares stay. Import
     `../microvm/work-mounts.nix` and write `/etc/nixarchy/work` from the
     machine's shares.
   - **`systemd.services."microvm-virtiofsd@${name}"`:** a drop-in for each
     machine that has shares, with an `ExecStartPre` that runs the rule on
     the real path of each source.
   - **Assertions:**
     - the rule on each source as written, using `self.lib.refusedShare`,
       or a direct import of the lib file if `self` is not in scope;
     - tags are well-formed and unique;
     - a null `user` handled per decision 9.
   - **Check, written in this step,** as an evaluation test in
     `tests/microvm-template.nix`:
     - a machine sharing `/home/<owner>/src` evaluates;
     - one sharing `/home/<owner>/.ssh`, `/home`, `/var/lib/microvms/x` or
       `/home/<owner>` fails its assertion, with the reason;
     - one with tag `work0` fails;
     - a share defaults to `readOnly = true`, uses `virtiofs`, and is
       mounted at `/mnt/.share/<tag>`.

5. **The checks** (coder).
   - **`tests/microvm-mutations.sh`:**
     - every case in decision 6 is refused with its reason, and leaves no
       VM directory;
     - `~/src:/work` is accepted as `ro` and written to `<dir>/work`
       correctly;
     - `list --json` shows the share, and shows `[]` for a VM without
       shares;
     - stub `virtiofsd` to create its socket and wait, and check:
       - that the daemons start in the VM's directory;
       - that a failed runner leaves no daemon behind;
       - that the lock is free afterwards, so an immediate second `run`
         gets past the lock;
     - a symlink swapped between `create` and `run` is refused at `run`.
   - **`tests/microvm-template.nix`:**
     - stub `virtiofsd` for the fake runners;
     - every disposable runner has the four slots;
     - the permanent fixture has none;
     - check (h) still passes.
   - **`tests/microvm-boot.nix`:** give `machines.sandbox` (`:79`) a
     read-only share of `/home/alice/src`, in a real `0700` home holding
     `f`, mounted at `/srv/share`, plus one `readOnly = false` share. In
     `testScript` (`:116`), check as the guest user:
     - `f` is readable;
     - writing it and creating `g` both succeed;
     - writing the raw lower `/mnt/.share/<tag>` fails;
     - after a reboot of the machine, the overlay's changes are gone;
     - on the host, the read-only source is byte-identical;
     - the `rw` share wrote through.
   - **`tests/microvm-work-slots.nix`,** a new disposable end-to-end test
     (amendment 7):
     - a test node with a normal user;
     - a TCG runner built with `mkMicrovm [ work-slots test-probe ]`. The
       test-probe module runs at boot as the guest user. It reads one `ro`
       and one `rw` slot, writes the results to `/mnt/host/result`, tries a
       raw write to `/mnt/.work/0`, and powers off;
     - the node seeds the VM's `current` link and `work` file, runs
       `nixarchy-vm run --prebuilt <name>` as the user, then checks
       `share/result` and that the `ro` source is byte-identical;
     - exposed as `checks.<system>.microvm-work-slots`.
   - **Check:**
     - `nix build .#checks.x86_64-linux.microvm-template`;
     - `nix build .#checks.x86_64-linux.microvm-boot`;
     - `nix build .#checks.x86_64-linux.microvm-work-slots`;
     - `bash tests/microvm-mutations.sh <built nixarchy-vm>`;
     - each new assertion must fail on `0ca0e8ad` first, where it can run
       there.

6. **Skills and docs** (coder).
   - **`pkgs/omarchy/skills/ai-mirror/SKILL.md:39-43`:**
     - keep `--template nixarchy-desktop`, and add
       `--share <worktree>:/work` to the create example, read-only with
       writes kept in the guest;
     - replace "Files go through … share" with `--share`, keeping `/mnt/host`
       for small hand-offs.
   - **`pkgs/omarchy/skills/microvm-sandbox/SKILL.md`:** if it exists
     (#2037 landed), add a "Sharing folders" section. Otherwise create it
     with frontmatter `name: microvm-sandbox`, a one-line description, and
     that section, which covers:
     - read-only by default;
     - the four slots;
     - `:rw` only for a worktree you mean to change;
     - the refused list and why;
     - "a VM does not protect what you share".

     Install it the way ai-mirror is installed: find that with
     `grep -rn "skills/ai-mirror" modules pkgs flake.nix`.
   - **`readme-counts.sh` and the README skill count:** teach the new
     number-word in the same commit.
   - **`docs/manual/sandboxes.md`:**
     - qualify `:151` ("one directory at `/mnt/host`, and nothing else") to
       say "plus any folders you share, read-only by default";
     - add a "Sharing a folder" section after "What is inside" (`:124`);
     - add an "Upgrading: shares are now read-only" section after
       "Upgrading from before #1100" (`:297`).
   - **Check:**
     - the readme-counts check passes;
     - the docs check, if there is one (`grep -n docs flake.nix`);
     - the built closure contains `share/omarchy/default/agents/skills/microvm-sandbox/SKILL.md`.

## Tests

- Each step's check, in order.
- `nix flake check --no-build` evaluates, apart from the unfree
  `superwhisper` failure already on `main`.
- **Live on p620,** with no `nixarchy-apply`:
  - push the branch;
  - build the CLI from it;
  - `create t1 --share ~/src/<a repo>:/work`, then `run --detach t1`;
  - confirm `readlink <dir>/current` equals `nix build .#microvm-shell`
    from this branch, not `main`;
  - in the guest, edit a file in `/work` and build;
  - on the host, `git status` stays clean;
  - `stop t1`, then `rm t1`.

## Rollback

Revert the step commits.

- **Disposable VMs** keep any `<dir>/work` file, which an older CLI
  ignores.
- **Permanent machines** return to read-write 9p shares, as before.

## Review log

**Codex plan review (2026-12-01, first draft).** All 10 findings were
confirmed against the code. The owner decided finding 3. The rest are
folded in above, and in the spec's amendment.

1. **Critical: the VMs' state roots were not refused.** Fixed in
   decision 9 and step 1's table.
2. **Critical: a path was checked at create but served at run.** Fixed in
   decision 7: the launch-time check is bound to an fd. Permanent machines
   get an `ExecStartPre`.
3. **High: the owner-run daemon cannot start.** Upstream's supervisor is
   `user = "root"`, and the VM directory is `0750 microvm:kvm`. The owner
   chose upstream's root daemon (decision 8).
4. **High: the daemons started before `cd`.** There was also no cleanup,
   and they inherited the lock. Fixed in decision 7.
5. **High: mount prerequisites.** Fixed by decision 10's one mount unit,
   with per-entry checks.
6. **High: the disposable end-to-end test had been dropped.** Restored as
   `tests/microvm-work-slots.nix`.
7. **Medium: manifest and guest-path contracts.** Fixed in decisions 6, 7
   and 11.
8. **Medium: a null owner, and unsafe tags.** Fixed in decisions 8 and 9.
9. **Medium: checks that could not prove their result:**
   - refusals now check the reason, with real directories;
   - step 2 reads the installed socket file, with `toString`;
   - step 4 writes its own fixture;
   - `virtiofsd` is stubbed in the template check;
   - the live check confirms the runner's revision.
10. **Low:** check (h) is at `:1066`. The manual's "nothing else" is
    qualified, the `--template nixarchy-desktop` example is kept, the
    install and count check is named, and the skill is extended if #2037
    landed.

## Deviations during implementation

- **Step 2** (the coder, plus one lead fix):
  - **A second wiring site.** `work-slots.nix` is also added to the
    `checkInputs` mirror of the disposable runners (`flake.nix` near
    `:984-1000`). Otherwise the checks would build runners that differ from
    the shipped ones.
  - **The manifest's first field** is a slot (relative, meaning
    `/mnt/.work/<field>`) or a lower (absolute, used as is). That reconciles
    decision 7 (`<slot>`) with decision 10 (`<lower>`).
  - **The guest-path rule is applied after `realpath -m`,** so `//etc` and
    guest symlinks cannot get around it. The lead added the refusal of a
    **parent** of a protected path, so `/mnt` cannot hide `/mnt/host`. Step
    3's CLI rule must refuse parents too.
  - **Each overlay upper copies the lower's owner and mode,** so the guest
    user can write in the merged root.
  - **`RemainAfterExit` on the unit.** The slot shares set
    `source = "work-empty"`, because the option requires one.
- **Step 3** (Codex):
  - **`/proc/self/fd/N` is rejected** by virtiofsd's namespace setup, which
    replaces `/proc` before it opens the root. So the plan's fallback
    applies:
    - the CLI opens the directory, checks the descriptor's real path
      against the stored path and the rule, and passes that checked real
      path;
    - a race remains between that check and virtiofsd opening the path.
      It is recorded in the code as a `shortcut:` comment, and it is a
      follow-up once virtiofsd accepts a descriptor.
  - **Ownership:** the caller maps to namespace root
    (`--uid-map=:0:$uid:1:`, `--gid-map=:0:$gid:1:`), and is presented to
    the guest as `1000:100` (`--translate-uid=map:1000:0:1`, and the gid
    equivalent). That depends on the guest `dev` user being `1000:100`.
    Step 4 pins both in `work-slots.nix`.
  - **The runner is launched as a child** with `env --default-signal=INT,QUIT`
    and stdin passed through. A runner without the slots still `exec`s as
    before, and refuses if the VM has shares.
  - **The lead also updated the exact-keys assertion** in
    `tests/microvm-template.nix` (b) to include `shares`. The check would
    otherwise fail between steps 3 and 5.
- **Step 5:** Map the disposable manifest's `workN` field to
  `/mnt/.work/N` and reject other relative fields. The CLI writes the
  slot tag, and the guest mount point uses its numeric index.
- **Step 6:** Synchronize the packaged skill inventory in
  `.github/workflows/build.yml` and the published skill counts under
  `docs/`. The word table already supports twenty-three.
- **Review fixes:** Test the permanent unit against a share symlink
  retargeted to a protected directory. The CLI reports an unavailable
  user namespace before starting daemons. The template check's older
  fake runners do not declare slot sockets and do not start a daemon.
  The slot-aware mutation fixture stubs it and checks its lifecycle.
  Route the nested disposable VM test through the existing KVM-backed
  nightly MicroVM job. The hosted PR job cannot boot the nested test in
  its budget.
- **Step 5 fixture:** The nested disposable guest stalled before userspace
  on three attempts, including with KASLR disabled. With owner approval,
  boot the same TCG guest directly in the Nix build sandbox on the existing
  nightly runner. Create the fixture through `nixarchy-vm create` and keep
  the same overlay and write-through assertions. The permanent fixture
  starts with a real directory and substitutes the protected symlink only
  after checking the successful boots.
- **Step 5 greeter check:** The independent `greetd` suite on this branch
  hit the same stale logind user-manager row documented in the approved
  #1985 edge plan. Backport `2065061a` in `tests/greetd.nix` so only
  `manager` and `manager-early` rows are excluded from the session check.
  The PAM rejection, login, and greeter assertions stay in place.
- **Step 5 plugin check:** Hosted CI queried the plugin registry after Home
  Manager restarted the shell and got an empty list while it was starting.
  Backport the bounded registry wait from `9b9e1936` in `tests/plugin.nix`.
  Require the same declarative plugin ID and disabled state and keep the
  inotify assertion.
- **Owner review, steps 2 and 5:** Keep the staging mount required.
  Request and order after disposable lower mounts, with `nofail` on
  those filesystem entries. The real runner fixture deliberately uses
  an invalid guest device tag for slot 0 and checks usable overlay and
  write-through mounts in later slots.
- **Owner review, steps 4 and 6:** Document explicit startup ordering
  for services using permanent shares, with a manager-side mount assertion
  for each target before the consumer sets up its mount namespace.
  Bring the permanent-share section from `a37f6584` into the packaged
  `nixos` skill and include the same ordering guidance.
- **Follow-up to #2039 (boot ordering):** Give permanent share lowers
  `nofail`, with the mount service wanting and ordered after each one. Order
  the overlay and bind service before `local-fs.target`, so ordinary guest
  services wait for the mount attempts even without the explicit ordering
  above. Pull it in with a soft dependency and order it before poweroff
  unmounts. Wait for declared guest volumes so a later volume mount cannot
  hide a share. Cover both guest configurations with an evaluation check.
- **PR #2039 docs review:** The nixos skill gains a section on permanent
  machines and their shares, including the reserved guest paths, because the
  owner asked for the skills to cover the new feature.
- **agy diff review of the fixes:** Order the mount service after
  `local-fs-pre.target`, since it has no default dependencies. The boot check
  fails on any `ordering cycle` in the guest journal. The consumer's comment
  now says it is ordered by `local-fs.target`, not `RequiresMountsFor`.
  Accepted without change: nothing unmounts the overlays before
  `umount.target`, and systemd-shutdown's final loop handles them. A failed slot
  at runtime is already covered by `tests/microvm-work-slots.nix`, which gives
  slot 0 a tag no device offers.
