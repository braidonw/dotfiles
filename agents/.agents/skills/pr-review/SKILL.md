---
name: pr-review
description: >-
  Produce a fresh review of SOMEONE ELSE'S GitHub pull request: check the PR out
  (inside herdr or Rex, into a throwaway review worktree with its own workspace and a new
  agent session; otherwise into the current worktree), run the diff-review skill
  against it, and report the findings. The PR gets reviewed on every diff-review
  axis at once, UI included when it touches pages. Use
  whenever the user wants to review a PR from GitHub: "review PR 7401", "review
  this PR <url>", "run both reviewers on #7380", or discovery asks like "what PRs
  should I review?", "any PRs from the team to look at?", "show me PRs I haven't
  reviewed yet". It accepts a PR number or URL directly, or lists open PRs by
  other people (excluding bots like dependabot/renovate, drafts, and PRs the user
  already reviewed that have no new activity since) for the user to pick from.
  This is the opposite of pr-feedback, which reads the comments left on
  the USER'S OWN PR rather than producing a review of someone else's. For a
  status sweep across many PRs rather than a deep look at one, that's pr-board.
  Always ends with a file/line list of suggested review comments in chat, marking
  the ones to hold the PR on, and opens the PR in Chonk for the user to write
  them, so it also covers "give me comments I can leave on that PR". Does NOT
  push, comment, or approve on GitHub; the user submits the review from Chonk.
---

# PR review

Review a pull request off GitHub. This skill is the glue between `gh` and the
`diff-review` skill: it works out which PR, checks its branch out into the
current worktree safely, runs the review against the PR's own base branch, and
reports back. The review logic itself is not reimplemented here. `diff-review`
owns that, including the Codex axis and how an unavailable Codex is reported.

Two ways in:

- **Targeted**: the user names a PR (number or URL). Go straight to checkout.
- **Discovery**: the user asks which PRs to review. List candidates first, let
  them pick, then checkout and review each chosen one.

## Step 1: Choose the PR(s)

**If the user gave a PR number or URL**, use it directly. Skip to Step 2.

**If the user is asking what to review**, run the bundled discovery script
(from this skill's `scripts/` directory, using the skill base directory
announced when the skill loaded). It shells out to `gh`, so `gh` must be
installed and authenticated:

```bash
python3 <skill-dir>/scripts/list_review_candidates.py            # actionable set
python3 <skill-dir>/scripts/list_review_candidates.py --author alice
python3 <skill-dir>/scripts/list_review_candidates.py --all      # + reviewed-and-quiet
python3 <skill-dir>/scripts/list_review_candidates.py --include-drafts
```

It returns JSON: the `viewer` login, `candidates` (each with `number`, `title`,
`author`, `status`, and a `note`), and `skipped` counts. It has already applied
the filters the user asked for:

- open PRs authored by **other people**. The viewer's own PRs are dropped.
- **bots excluded**. Dependabot, renovate, and anything GitHub flags as a Bot.
- **drafts excluded** (unless `--include-drafts`).
- **already-reviewed-and-quiet excluded**. If the viewer has an existing review
  and nothing has happened since, it is hidden (shown only with `--all`).

The `status` on each candidate is the point of the filtering:

- `unreviewed`: never reviewed by the user.
- `new_activity`: the user reviewed it, but there are **new commits or new
  comments/replies since** their last review. The `note` says what is new (e.g.
  "since your review: new commits pushed; new comments from @alice"). These are
  the "you've seen it, but there's something new to be aware of" cases.

Present the candidates as a short table (number, author, status, what's new,
title), `new_activity` first. Mention the skipped counts in a line so the user
knows what was filtered ("12 of your own, 4 bot PRs, 2 drafts hidden"). Then ask
which to review. Default to reviewing **one at a time**. A full review takes a
few minutes each; if the user wants several, confirm before looping, and do them
sequentially, since each needs the branch checked out.

## Step 2: Check the PR branch out (safely)

Read the PR's head commit first: `gh pr view <number> --json headRefOid,url`.

**Already at the head** (`git rev-parse HEAD` equals `headRefOid`): this is a review worktree, so skip to step 4 below and review in place.

**Inside herdr or Rex** (`~/.agents/bin/terminal.sh backend` prints `herdr` or `rex`, not `none`), unless the user asked to review in the current worktree: hand the review to a throwaway worktree and a fresh session, then stop. The current checkout stays untouched.

1. Run the hand-off outside the sandbox. `<repo-dir>` is `.` (any checkout of the repo works), `<number>` is the PR number (take it from the URL when given one), `<claude|codex|pi>` is your own harness's kind, and `--note` carries any user instruction for the review (skip Codex, focus areas, the `new_activity` note). Leave `--note` out when there is none.
   ```bash
   ~/.agents/bin/pr-agent.sh review <repo-dir> <number> --kind <claude|codex|pi> --note "<instruction>"
   ```
2. The script fetches the PR head into a new detached worktree named `<checkout>-review-pr-<number>` beside the main checkout. It opens that path as a workspace (in Rex, a tab in the shared `worktrees` session), starts the agent on `/pr-review <url>` with the note appended, starts the cleanup watcher detached so it outlives this session, and prints `<workspace-or-tab>\t<agent-pane>`. On a non-zero exit, stop and relay its stderr to the user. An existing worktree at that path, from an open or kept review, is one cause.
3. When the review agent exits or its pane closes, the watcher stops any worktree preview and deletes its volumes, removes the worktree, then closes the workspace. It keeps everything, and raises a notification, when the worktree has uncommitted changes or its HEAD has moved off `headRefOid`.
4. Tell the user the workspace label and agent name, and that exiting the review session cleans up both, unless they leave changes or commits in the worktree.

Completion criterion: `~/.agents/bin/terminal.sh pane-state <agent-pane>` exits 0 and `pgrep -f watch_pr_session` finds the watcher. `<agent-pane>` is the second field of the script's output. Steps 3 to 6 run in that session.

**Otherwise**, the user wants the PR in the current worktree, which means switching branches.
Do not clobber uncommitted work:

1. **Guard the working tree.** Run `git status --porcelain`. If it is not clean,
   stop and tell the user what is uncommitted, and ask whether to stash
   (`git stash push -u`) or abort. Never silently discard or stash their work.
2. **Record where they were** so you can offer to return: capture the current
   branch with `git rev-parse --abbrev-ref HEAD` (note it may be a detached HEAD).
3. **Check out the PR** in the current directory:
   ```bash
   gh pr checkout <number>
   ```
   If this fails because the branch is already checked out in another worktree,
   say so and stop. Do not force it; the user can review it from that worktree
   instead.
4. **Read the PR metadata**, which supplies both the fixed point and the spec:
   ```bash
   gh pr view <number> --json number,title,url,body,baseRefName,headRefName,author
   ```
   `baseRefName` (usually `main`) is what the review must diff against, not the
   branch the user happened to be on before.

## Step 3: Run diff-review against the PR's base

Invoke the `diff-review` skill now that the PR branch is the
current branch, and carry it out fully. Two things it would otherwise have to
ask for, which this step supplies:

- **The fixed point is `baseRefName`.** Pass it explicitly so `diff-review` skips
  its "ask the user" branch, and so every axis, Codex included, diffs the same
  range.
- **The spec comes from the PR.** Resolve it in this order, and pass whatever
  resolves as the Spec source: any issue the PR body or its commits reference
  (`#123`, `Closes #45`, a Linear key), fetched via the tracker workflow in
  `~/.agents/skills/setup-braidon-skills/locate.md`; failing that, the PR body
  itself, which is the author's own statement of intent and is a legitimate spec
  for "does the diff do what it claims". If neither resolves, say so and let
  `diff-review` skip the Spec axis.

The Codex axis runs by default. If the user asked to skip it ("no codex",
"claude only"), pass that through.

If Step 1 flagged this PR as `new_activity`, add that context up front so the
review is framed usefully, e.g. "you last reviewed this on <date>; there are new
commits since, so focus on what changed", but still run the full review.

## Step 4: Report the axes

`diff-review` produces the aggregated report. Prepend the PR's identity so it is
clear what was reviewed:

```
## Review of PR #<number>: <title> (@<author>)
<url>
Base: <baseRefName> | Spec: <issue ref, "PR body", or "none found">
<if new_activity: one line on what changed since the last review>
```

Then the `diff-review` output as it stands: the numbered list under its axis
headings, and the footer.

## Step 5: Consolidate the findings into PR comments

Step 4's report is organised for **reading**. This step produces the second artifact, organised for **posting**. It is a chat list with one deduplicated comment per issue, each anchored to a file and line. The user works down it with the PR open in Chonk, writing the comments they agree with. Both artifacts ship, in this order, every time.

`diff-review` keeps its axes separate and forbids merging or reranking them, and
Step 4's report stays exactly as it is. This step reads that report and builds a
different thing for a different purpose, so an issue three axes raised becomes
one comment here while still appearing three times above.

**Anchor every line number yourself.** The axis sub-agents cite lines from a
diff, and a diff's hunk numbering is not the file's. Open each file at the head
commit and confirm the line before writing the comment. A comment anchored to
the wrong line costs the author more than no comment. State the head SHA once at
the top of the list so the author knows what the numbers are relative to.

Then group by where GitHub can put them:

- **Inline comments**, for files in the diff. GitHub anchors a review comment to
  a line only in a file the PR touches.
- **Top-level comments**, for everything else: a finding about a file the PR does
  not touch (a caller it should have updated, a sibling it now duplicates), a
  missing migration or backfill, anything repo-wide. These are often the most
  important findings, so they get their own group rather than being dropped for
  want of a line to hang on.

Open the list with one line naming the entries to hold the PR on. Number the entries. Each is `file:line` and a severity, marked `hold` where you would hold the PR on it, then the comment body in its own four-backtick code block so it copies cleanly. Draft every body against `comment-style.md` in this skill's directory. The body is the text the author reads, so it carries no severity. Group inline comments by file, in the order `gh pr diff <number> --name-only` gives, and by line within a file, so the list follows the diff. Put top-level comments worst first.

UI findings become comments like any other. Each one's chat entry also carries the screenshot path, and its body leaves the path out, since a local path means nothing on GitHub.

Where a finding follows an existing pattern in the codebase, say so in the
comment. "This clones the module beside it" and "this author invented something
odd" call for different responses from the author, and only the first is true.

**Completion criterion**: every finding from every axis appears in the list
exactly once, or is dropped with a one-line reason. A Keep is dropped, and its
reason is already in Step 4. A Weigh becomes a question. A corroborated finding
collapses into a single entry carrying the strongest evidence from each axis
that raised it.

**Open the PR in Chonk** once the list is complete, with `open "chonk://open-url/<pr-url>"`, outside the sandbox. Then tell the user to write the comments they want in the PR's Changes tab and submit with **Review**. Top-level comments go in the review summary. `chonk agent` threads stay local and never reach the PR, so the chat list is the only handover. If the link fails, give the user the PR URL. When the UI axis took screenshots, also name the screenshot folder, so the user can drag the images into the posted comments on GitHub.

Close with the caveats the user needs before posting in their own name: any axis
that did not run (a failed or skipped Codex leaves every finding as one model's
opinion), and what was read rather than executed.

## Step 6: Offer fixes, then restore

Offer to apply fixes only after presenting both artifacts, and note that the
fixes would land on the PR author's branch you have checked out. Make sure the
user actually wants to commit onto someone else's branch before editing
anything.

Finally, offer to put the worktree back where it was:
`git checkout <recorded-branch>` (and `git stash pop` if you stashed in Step 2).
Leave the worktree as you found it unless the user wants to keep exploring the PR.
In a review worktree there is nothing to restore. Exiting the session removes the worktree and its workspace. If you applied fixes there, tell the user the watcher will keep the worktree, so they push or discard the fixes and then run `git worktree remove <path>` from the main checkout and close the workspace.

## Notes

- **Never write to GitHub.** No `gh pr comment`, no `gh pr review`, no approve or request-changes, no push. This skill reviews locally and reports; posting the review back is a separate, explicit request. Step 5's comments are suggestions, and the user writes and submits their own from Chonk. Hand over the list and stop there.
- **Bots are excluded by design**, because dependabot/renovate PRs are not what a
  full review is for. If the user explicitly wants one reviewed, take the number
  directly (Step 2) rather than going through discovery.
- **`new_activity` counts both new commits and new comments** since the user's
  last review. New commits usually matter most, because the code changed, so call
  them out. The bar for "new" is strictly after the timestamp of the user's most
  recent review on that PR.
- **Any language works.** `diff-review` runs a Language axis only for languages
  with a `<language>-review` skill installed, and reports which languages in the
  diff had no lens. A PR in a language with no skill still gets the other axes.
