# Feedback: issues, routing, review

## Here or upstream?

Ask: **would this happen on Arch?** Yes: it is Omarchy's, report it at omacom/omarchy. No, or
it involves the Nix store, a rebuild, the machine's apps.nix, a hardcoded `/usr` path or a command that
works on Arch and not here: it is nixarchy's. Unsure: file it here.
`pkgs/omarchy/skills/nixarchy/contributing.md` has the full routing rules, and a patch carried
here is re-applied at every Omarchy bump, so a fix to Omarchy's own behaviour belongs upstream.

## Filing an issue

- Use a template in `.github/ISSUE_TEMPLATE/`.
- Search by the behaviour first, not by the implementation you expect to be missing
  (§12 (Issues, milestones and the board)).
- Give every issue an area label and a milestone when you file it, or it is invisible to every
  view that groups by them; `Keeping the lights on` holds small fixes.
- Never apply the `epic` label without its README Roadmap row and milestone: an epic without a
  row turns `main` red (§11 (What not to do without asking a human)).
- A partial fix says `Refs #N`, never "closes #N in part", which closes it (§8 (Commits and pull requests)).

## Your pull request

- Fill in `.github/PULL_REQUEST_TEMPLATE.md`, including the red output of your check.
- Link the intent, spec and plan.
- List the checks you ran locally and the ones you could not, with the reason.
- Batch your pushes; each push restarts your CI run.
- After anything merges to `main`, rebase and let the checks run again before merging yours
  (§9 (Territory, and the failure no single PR can see)).

## Answering review

- Treat every finding as a claim to verify, not an instruction: confirm or refute it against
  the code, then fix or explain.
- A finding that changes the work goes into the plan's Deviations in the same commit as the fix.
- A check that turned red after a deliberate design change: first ask whether it still
  describes the property it protects, and say in the PR if you retargeted it (§1).

## Reporting what you learned

A general lesson (a Nix mechanic, a way a check stops checking) goes into the right `AGENTS.md`
in the same pull request, and gets a row in `lessons.md`. A specific fact belongs in the commit
message, where `git log -S` will find it. Contributors are thanked, and a red CI caused by the
project is said to be the project's.
