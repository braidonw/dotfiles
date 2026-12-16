---
name: receiving-code-review
description: "Weigh review findings before acting on them. Use whenever review feedback arrives: a review agent's report, a diff-review, plan-review or Codex pass, or a teammate's PR comments."
---

Review feedback is a claim about the code, not an instruction. Verify it, then act on what holds. Technical correctness outranks agreement.

## Steps

1. **Read all of it** before acting on any of it. Items are often related.
2. **Clarify first.** If any item is unclear, ask about it before implementing anything, including the items you do understand. Partial understanding produces the wrong fix. Say which items are clear and which need clarifying.
3. **Verify each finding against the code.** Open the cited line and read enough around it to judge. For each one, ask:
   - Is it correct for this codebase and its documented conventions?
   - Would the fix break existing behaviour?
   - Is there a reason the current code is the way it is? Check `git log` on the lines.
   - Did the reviewer have the full context?
4. **Run the YAGNI check.** When a finding asks to "implement it properly", grep for real usage first. If nothing calls it, the right fix is deleting it, not completing it.
5. **Give each finding a disposition.** A `diff-review` verdict is the reviewer's recommendation, so verify it like any other claim. Fix, Keep and Weigh usually land as Fix, Dismiss and Ask the user. Keep its numbers, so the user can answer by number.
   - **Fix**: correct and worth doing.
   - **Dismiss**: wrong, already handled, or contrary to a documented convention. Give a one-line technical reason.
   - **Ask the user**: it contradicts a decision the user already made, or it is an architecture or product call. Stop and raise it rather than applying it.
   - **Can't verify**: say what would verify it (a run, prod data, access) and ask whether to proceed.
6. **Publish to Chonk** when you are triaging a `diff-review` report for the user, rather than as a sub-agent briefed to report back. Before fixing anything, publish every finding through the `chonk-notes` skill against the review's fixed point. A re-review publishes to the same Chonk review, whose base stays at the original fixed point. Each thread reads `<Disposition>: <finding>. <reasoning>`, with the disposition one of `Fix`, `Dismiss`, `Ask the user` or `Can't verify`. Reply `Fixed: <what changed>` on the thread as each fix lands.
7. **Fix in order.** When "Re-reviewing fixes" below applies, set the review point first. Blocking issues (breakage, security) first, then simple fixes, then complex ones. Verify each fix before starting the next.
8. **Re-review the fixes** as below.
9. **Report** what was fixed, what was dismissed with its reason, and what is waiting on the user.

## Re-reviewing fixes

Code written to answer a finding gets less scrutiny than the original change, so a fresh reviewer reads it. This applies to a reviewer's findings on code you own. Skip it when you are briefed to report back, when every fix is wording, naming or comments, or when the comments are the user's own in Chonk, since the user is reading those fixes.

1. **Before the first fix**, commit any of your own outstanding work and note `git rev-parse HEAD`. That SHA is the **review point**.
2. **Commit the fixes**, then spawn a fresh `review` agent. Give it the review point and ask for `diff-review` in fixes mode. In a harness with no such agent, run it yourself. Leave out what the findings were and how you fixed them.
3. **Triage what it returns** with the steps above. If that leads to new fixes, note a new review point first, commit them, and re-review once more.

Two re-reviews is the cap. After the second, apply what is settled and name the commits no reviewer has seen.

## Tone

Skip performative agreement and thanks. State the fix, or show it in the code. When you pushed back and turn out to be wrong, say what you checked and what you found, then fix it. No apology and no defence of the earlier position.

Reviewers are wrong in predictable ways. They flag a deliberate let-it-crash bang call as unhandled, ask for defensive branches the codebase avoids on purpose, or propose an abstraction for one caller. Those are dismissals, not findings.
