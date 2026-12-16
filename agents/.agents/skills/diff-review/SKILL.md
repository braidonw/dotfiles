---
name: diff-review
description: "Review the diff since a fixed point along separate axes and return a numbered list of Fix, Weigh and Keep calls. Use when the user wants a branch, a PR or work-in-progress changes reviewed, asks to \"review since X\", wants a two-model review, asks whether a change can be simplified, or when another skill needs a review or a re-review of fixes."
---

Review a diff along separate **axes**. Each axis runs as its own parallel sub-agent so none pollutes another's context. This skill then turns their raw findings into one decision list.

| Axis | Asks | Runs when |
| --- | --- | --- |
| Standards | Does it follow this repo's documented standards? | always |
| Spec | Does it do what the issue or spec asked? | a spec exists |
| Prose | Do the comments and docs earn their length? | always |
| Tests | Do the tests flake, miss the new behaviour, or cost too much? | the diff touches code |
| Database | Are migrations, transactions, queries and stored values safe? | the diff shows a database signal |
| Multi-user | When two actors hit the same row, does the stored row decide and the loser recover? | the diff touches a write path |
| Language | Does it pass the `<language>-review` skill? | such a skill is installed |
| Simplification | Is there less code that does the same job? | unless asked to skip |
| Codex | What does a different model see? | unless asked to skip |
| UI | Does the page render and behave at desktop and mobile? | the repo has ui-check notes |

Locate this repo's agent docs per `~/.agents/skills/setup-braidon-skills/locate.md`. If no tracker file resolves, tell the user to run the setup-braidon-skills skill.

## 1. Pin the range

The fixed point is whatever the user or calling skill said: a SHA, branch, tag or `HEAD~5`. Ask when none was given. For a plain branch name use `origin/<branch>` when it exists, since a local branch goes stale. Resolve `<base>`, the SHA from `git merge-base <fixed-point> HEAD`, and use that SHA everywhere so every axis reads the same range.

Capture two commands for the sub-agents: the diff, `git diff <base> HEAD`, and the commit list, `git log <base>..HEAD --oneline`. When the caller limits the review to some paths, append `-- <paths>` to both.

When `git status --porcelain` is non-empty, the uncommitted work is part of the review. Use `git diff <base>` instead, and give the sub-agents the untracked files from `git ls-files --others --exclude-standard` to read whole, since no diff shows them. Say in the footer that uncommitted work was reviewed.

**Fixes mode.** When the caller asks for a re-review of fixes, the fixed point is its **review point**, the SHA `HEAD` had before the fixes were committed. Review the commits only, leaving uncommitted work out. When the tree is dirty, read files with `git show HEAD:<path>` and search with `git grep <pattern> HEAD`, in step 5 as well, and tell each sub-agent to do the same. Run Codex, plus Tests, Database and Multi-user where step 3 opens their gates. Leave the other axes out. If Codex does not run or fails, spawn one sub-agent under a `Correctness` heading in its place, briefed to find bugs the fixes introduced, so the fixes always get a correctness read.

Done when the fixed point resolves and there is a diff or an untracked file to review. A bad ref or an empty diff fails here, not inside the sub-agents.

## 2. Gather the sources

**Spec**, in this order: an issue referenced in the commit messages or branch name, fetched through the tracker file; a path the user passed; a spec file under `docs/`, `specs/`, `.scratch/` or the external agent docs root that matches the branch or feature. If none turns up, ask. If there isn't one, the axis is skipped.

**Standards**: whatever in the repo documents how code is written, such as `CLAUDE.md`, `AGENTS.md`, `CODING_STANDARDS.md` or `CONTRIBUTING.md`.

**Languages**: map the file extensions in the diff to languages. Each language with a `<language>-review` skill available, globally or in the repo, gets one Language sub-agent. Name the languages with no skill in the footer.

## 3. Open the gates

Judge by files that run. Markdown that quotes code opens no gate.

- **Tests** opens when the diff touches code, whether or not it touches a test file. New behaviour with no test is what this axis exists to catch.
- **Database** opens on a migration, a schema change, a `Repo.` or query call, raw SQL, or a value removed from any literal list that is not a list of field names. A removed value often arrives with no migration, yet every stored row that holds it stays.
- **Multi-user** opens on a write call (`Repo.insert`, `update`, `delete`, `update_all`, `Ecto.Multi`, raw SQL, or the equivalent elsewhere), a LiveView `handle_event`, a controller action, or a background job's worker code, enqueue or uniqueness options.
- **Simplification** and **Codex** close only on request ("no codex", "correctness only"). Codex also closes when the host harness is itself Codex.

Done when every axis in the table is either running or has a one-line skip reason.

## 4. Spawn the sub-agents

Send one message with one `general-purpose` sub-agent per running axis. In Claude Code, give Codex `model: "sonnet"` and every other axis `model: "opus"`.

Every prompt carries the diff command, the commit list, and the axis's sources and brief below. All but UI and Codex, which have their own formats, also carry this contract:

> Return a flat list of findings and nothing else. One claim per line, as `<file>:<line or -> | <claim in one line> | <category> | <evidence, at most two lines>`. Open each file you cite and take the line number from the file, not the diff hunk. A documented repo standard overrides a baseline, and baseline findings are judgement calls. Skip anything tooling enforces. Return "No findings" if there are none. Edit nothing. Do not call the advisor.

Paths below are relative to `~/.agents/skills/`. Pass them as absolute paths for the sub-agent to read.

- **Standards**. Sources: the standards files, `diff-review/reference/smells.md`. Categories: `hard` for a breach of a documented standard, citing the file and rule, or `judgement` for a smell, named. Files with a Language sub-agent get the documented standards and the smells only.
- **Spec**. Source: the spec's path or contents. Categories: `missing`, `creep`, `wrong`. The evidence quotes the spec line.
- **Prose**. Source: `diff-review/reference/prose.md`. Categories: `grammar`, `style`, `length`, `noise`. The evidence quotes the text.
- **Tests**. Source: `diff-review/reference/tests.md`. Categories: `flake`, `coverage`, `cost`. Map each new or changed behaviour to the test that exercises it.
- **Database**. Source: `elixir-style/references/data-and-concurrency.md`, sections 2 to 6. Categories: `transaction`, `migration`, `rollback`, `retired-value`, `performance`. For a value removed from an allowed list, grep the repo for the value and for every reader of the list.
- **Multi-user**. Source: `elixir-style/references/data-and-concurrency.md`, section 1. Categories: `server`, `ui`, `test`. Each `server` and `ui` claim names the second actor and what it does between the first actor's read and write. Read past the diff: the callers of a changed context function, the context functions a changed LiveView calls, the code that queues a changed job, and the jobs that touch the same rows as a changed write.
- **Language**. Scope the diff command to that language's files. Brief: "Invoke the `<language>-review` skill and carry it out against exactly this diff, reporting in the contract's format with the skill's severity as the category. Offer no fixes. Skip the areas these other axes cover: <the running ones of Tests, Database, Multi-user>."
- **Simplification**. Sources: `diff-review/reference/simplification.md`, and the standards files as limits it may not cross. Categories: `delete`, `stdlib`, `native`, `shrink`, `blocked`. The evidence gives the line delta.
- **UI**. Brief: "Invoke the `ui-check` skill in review mode against this diff and report in its format. Edit nothing. Do not call the advisor." Say whether this checkout is a worktree or the main one. A cold preview can take 25 minutes, so expect it last.
- **Codex**. Use this brief in place of the contract:

  > Run `~/.agents/skills/gpt-code-review/scripts/codex_review.sh --base <base>` in the foreground and wait. It takes 2 to 10 minutes. Add `--focus "<text>"` if a focus was given, `--committed` in fixes mode, and `-- <paths>` last when the review is limited to paths. Then handle the exit code:
  >
  > - **0**: the last line is `REVIEW_SAVED: <path>`. Read that review and weigh each finding with the `receiving-code-review` skill, as a sub-agent reporting back. Return one line per claim, splitting a finding that bundles several, as `<file>:<line> | <claim> | <confirmed|plausible|rejected> | <evidence or reason>`, then the saved path.
  > - **4**: return `Skipped: <the reason on stderr>`.
  > - **3**: return `Skipped: no diff`.
  > - **anything else**: return `Failed: <the error>`.
  >
  > Edit nothing, apply no fixes, and do not call the advisor. Report only what the script produced. Reviewing the code yourself would put the host model's opinion where an independent one belongs.

## 5. Decide

The sub-agents return claims, not verdicts. Open the cited line for each one, read enough around it to judge, and give it a verdict. Codex's `confirmed`, `plausible` and `rejected` are claims like the rest, and your own reading decides.

- 🔴 **Fix**: correct, and worth changing.
- 🟡 **Weigh**: a genuine coin flip or a product call. State both sides. Use it rarely, since it hands the review back.
- ⚪ **Keep**: leave it as it is, with the reason. List these, because dropping one hides that the axis looked.

Two kinds of finding default to Fix:

- **A race** that names a real interleaving is Fix, however short the window. It is Keep only when a comment or documented standard records the outcome as a choice.
- **A retired value** is Fix by staged removal. It is Keep only when the spec, a commit message or the PR body records the accepted risk or links the stage that migrated the rows. A crash is never an accepted risk.

Done when every returned line has a verdict.

## 6. Present the list

Put each axis under its own heading, in the table's order, leaving out axes with no findings. Number continuously across headings, so "3 and 7" is a complete answer. Keep findings under the axis that raised them, unmerged, since a change can pass one axis and fail another. A problem you found yourself goes last, under `Reviewer's own reading`. The whole list ships, however long.

```
🔴 3. **<the claim in one line>** `lib/my_app/tracking.ex:42` (<category>)
   Fix. <one-line reason>
   <the evidence, at most two lines, or the screenshot path for UI>
```

Close with a footer:

- One line per axis: findings and how many are Fix, or its skip reason.
- `Corroborated: 3 and 9 (Codex and Multi-user)` for each site two or more axes flagged. Agreement is the strongest signal in the report.
- When Codex did not run, `Correctness: no second model read this.` In Claude Code add `Run /code-review`, which is the built-in correctness review.
- `Anything you don't mention stands as recommended. An unanswered Weigh stays Keep.`

When the user replies, act on exactly what came back. "2 keep, 5 let's talk" means fix the other Fix items without asking again. When another skill or agent called this one, the list is the final output, and the caller owns the reply and any fixes.
