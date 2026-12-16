# §7. Code rules the repo has already written down: history and cases

Moved verbatim from the root [`AGENTS.md`](../../../AGENTS.md) (#2302). The rule
itself stays in the root's §7, in a line or two; this page keeps the
incidents, measurements and reasoning behind it. Section references below
("§N", "above", "this file") are to the root as it stood when the text
was written.

## 7. Code rules the repo has already written down

Do not restate these in new comments; read them where they live, because the
files carry the full reasoning and the failure history.

- **Module priorities:** the header of `modules/services/default.nix`.
  `lib.mkDefault` on scalars; **plain assignment** on lists and attrsets
  (mkDefault on a merging type silently drops the whole contribution the
  moment the user adds an element — reproduced live, not hypothetical);
  `mkForce` never on anything a user would set. The two exceptions the tree
  carries are where the user asked for force through an option
  (`bootSplash = "force"`) and where it corrects nixpkgs' own literal that no
  user chooses (the rootless Docker unit's `ConditionUser`). One priority departs from
  mkDefault: boot.kernel.sysctl is at mkOverride 1250, because it merges through
  mergeOneOption and a user's own mkDefault would tie (modules/AGENTS.md, #1615).
- **Mode A is real.** Someone importing `nixosModules.nixarchy` into a
  configuration they already run must be untouched by anything opt-in.
  `tests/options.nix` asserts every option in both states for this reason —
  the off state is the one a refactor breaks quietly. (#180, open at the time
  of writing, adds `programs.nixarchy.installerManaged` to mark the other
  mode; check whether it has merged before referring to it.)
- **Reasoning lives in the directory's `AGENTS.md`, not in the code.** Each
  directory that has one — `installer/`, `modules/`, `pkgs/`, `tests/` — states
  its intent, what it owns, and which checks cover it, followed by the design
  reasoning and failure history. Claude Code loads the nearest one when it
  reads a file in that directory — through the `CLAUDE.md` symlink beside it,
  which is what makes that true (see the top of this file, and #836); other
  agents follow the same nearest-file rule against `AGENTS.md` itself.
- **What still belongs in the code is a short note that stops the next edit
  being wrong.** One to three lines, at the line it protects: an invariant, a
  gotcha, the reason a call is shaped the way it is. The test is whether
  somebody editing THAT line needs it in front of them. `runtimeInputs` needs
  the note that an undeclared command reads as a wrong answer rather than a
  missing one; the history of why a package is not in nixpkgs does not.
- **Long blocks move, they do not get deleted.** If an explanation is worth
  more than three lines, put it in the directory's `AGENTS.md` and leave a
  `# Why: <dir>/AGENTS.md#<anchor>` pointer. What was tried and what went wrong
  is still the most valuable thing to write down — it just belongs where it can
  be read without scrolling through it to reach the code.
- **A comment that narrates what the next line does is noise**, wherever it is.
- **`writeShellApplication` prepends `runtimeInputs` to the caller's PATH.** A
  declared command beats a PATH stub; an undeclared one depends on what the
  caller has installed, and a build does not catch its absence.
