---
status: approved
issue: 2080
author: x
---

# Intent: Reuse exact install proof paths

## Problem

From November 19 to December 3, 191 p620 install jobs consumed 76.3 runner
hours, including 26.3 hours spent publishing and checking proofs. The median
proof step took 9.1 minutes. In recent install jobs for #2079 and #2078 the
proof step still took about six minutes.

## Proposed outcome

Reuse exact build output paths with trusted evidence of a successful check.
Bring median proof publication and readback below two minutes over ten
comparable successful self-hosted install jobs.

## Affected users and systems

Contributors waiting on install CI, the p620 install runner, and the trusted
cache used to publish and check install proofs.

## Constraints

- Preserve every install gate and all three checks (`install`, `free-space`, and
  `installer-refusal`). Each check still requires evidence for its exact build.
- Preserve trusted-cache permissions. Publication failures stay visible and
  nonfatal.
- Keep this work independent of queue policy, releases, and other active issues.

## Open questions

None.
