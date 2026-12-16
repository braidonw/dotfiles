---
name: chonk-notes
description: "Chonk notes: request the user's review of local changes in Chonk, publish review findings as threads there, and address the comments the user leaves. Use when new code is finished and ready for the user's review, when receiving-code-review reaches its Chonk step, when opening local changes in Chonk for the user, or when the user asks to address, read or go through their Chonk comments."
---

Chonk is the desktop app the user reviews diffs in. Agents reach it through `chonk agent`. Read `chonk agent --help` and `chonk agent post --help` for the commands and the JSON shapes. This skill holds the workflow around them.

- **Threads are local.** They belong to one worktree and never reach GitHub. Comments on a GitHub PR are the user's to write, in Chonk's PR view.
- **The user owns the review base and the resolving.** You can read the base but not set it, and only the user resolves a thread.
- **Run every `chonk` command from the worktree under review, outside the sandbox.** It talks to the app over a local socket. Pass `--name claude`, or your own model family, on every `listen`, `post` and `request-review`.

## Open the review

1. Run `chonk review <worktree-root>`. It starts the app if needed and shows that worktree's diff.
2. Run `chonk agent threads` and read the `Review base:` line. When you have a fixed point, compare the base with `git merge-base <fixed-point> HEAD`. If they differ, ask the user to pick the right base in Chonk, then read it again.
3. Start the listener, as below, whether or not you have findings to publish.

If a command fails, say in one line that Chonk failed, with the error. The chat report carries the findings alone. Exit code 137 with no output means Santa blocked the binary.

## Publish findings

Each finding arrives from the caller with a file, a line and the comment text.

1. **Check for earlier threads.** When `chonk agent threads` already lists unresolved threads of yours from a previous pass, reply on the matching thread instead of starting a second one.
2. **Pick the source.** Use `review_diff` for a line in the diff. Use `working_tree_file` for any other line, and `source: null` for a finding with no file.
3. **Post one thread per finding**, in a single `chonk agent post` call. Build the JSON with `jq`, reading each comment's text from a scratch file with `--rawfile`, so quotes survive the shell. The batch is all or nothing. On an error, fix the named item and post the whole batch again.
4. **Keep the thread number** beside each finding.

Completion criterion: every finding has a thread number.

## Request review

Once the code is finished, with every `Fix` finding fixed and replied to, open the review as above if it is not already open. Then run `chonk agent request-review --name claude` once and keep listening. Later rounds happen as replies on the user's threads, so request again only for a new piece of work.

## Listen

Every time you open local changes in Chonk, run `chonk agent listen` in the background from that worktree, unless your listener for it is already running. A PR opened in Chonk gets no listener, because its comments go to GitHub. Each time it returns, start its `Next:` command in the background before doing anything else, then handle what it printed. Stop when the user says the review is finished.

## Address the user's comments

1. **Read every unresolved thread** with `chonk agent threads`. The ones that need you are those whose last comment is the user's.
2. **Weigh each comment** with the `receiving-code-review` skill. A comment can be a request, a claim or a question, and may overrule your finding.
3. **Act, then reply on the same thread**: `Fixed: <what changed>`, `Dismissed: <reason>`, an answer, or a question back. Commit only when the user asks.

Completion criterion: no unresolved thread ends on a user comment. Then give one line in chat with the count of each outcome and what is waiting on the user. The detail stays in Chonk.
