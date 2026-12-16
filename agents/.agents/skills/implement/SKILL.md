---
name: implement
description: "Implement a piece of work based on a spec or set of tickets."
---

Implement the work described by the user in the spec or tickets.

Use /tdd where possible, at pre-agreed seams.

Run typechecking regularly, single test files regularly, and the full test suite once at the end.

Work on a branch. From the default branch, create one first. Note `git rev-parse HEAD` as the fixed point before your first commit. Commit as you go, and include only files you changed for this work. Pushing is the user's call.

If you are a sub-agent, stop once the work is committed and report back, since the review belongs to the session that called you.

Otherwise, once done, have a fresh `review` agent run the diff-review skill from that fixed point, with the spec or ticket. In a harness with no such agent, run the skill yourself. Triage what it returns with the receiving-code-review skill.
