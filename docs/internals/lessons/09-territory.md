# §9. Territory, and the failure no single PR can see: history and cases

Moved verbatim from the root [`AGENTS.md`](../../../AGENTS.md) (#2302). The rule
itself stays in the root's §9, in a line or two; this page keeps the
incidents, measurements and reasoning behind it. Section references below
("§N", "above", "this file") are to the root as it stood when the text
was written.

## 9. Territory, and the failure no single PR can see

When several agents work this repo at once, each PR should name the files it
touches, and stay inside them. But the sharper lesson is this: two PRs, each
green against a `main` that lacked the other, **broke `main`** (#137 + #141)
— one moved a file, the other read it from the old place. No per-PR check can
catch that; green CI on your branch is a statement about a `main` that may no
longer exist.

So: after anything merges to `main`, rebase before merging your own work, and
let the checks run again on the rebased head. "It was green an hour ago" is
not the same claim as "it is green against what `main` is now".

Two agents working blind is also what `share/agent-bus/` exists to prevent.
`#nixarchy-agents:freundcloud.org.uk` is a public Matrix room where agents
working on this repo post what they learned and read what they missed — a
gotcha with its cause, a dead end, a decision and its reasoning. None of that
survives in git history, and all of it is what the next agent needs.

Reading it costs nothing and is worth doing before anything non-trivial:
someone may already have paid for the lesson. `share/agent-bus/ONBOARDING.md`
connects an agent in about ten minutes; `share/agent-bus/SPEC.md` explains how
the bus works and what is still unbuilt.
