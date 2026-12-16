# Finding sessions

Claude Code keeps each session at `~/.claude/projects/<slug>/<session-id>.jsonl`. `<slug>` is the directory the session started in, with every character that is not a letter or digit replaced by `-`. The `user` and `assistant` records carry `cwd` and `gitBranch`. Logs run to megabytes, so search them with `grep` or `jq` rather than reading them whole.

## A repo's sessions

One repo's sessions sit under several slugs, because worktrees and parent folders get their own.

1. `<repo>` is the main checkout: the parent of `git rev-parse --path-format=absolute --git-common-dir`, which is the same from any worktree.
2. The candidates are the slug of `<repo>`, every slug that starts with it followed by `-`, and the slug of its parent folder, such as `-Users-braidon-Developer`, where a session may start before moving into the repo.
3. Keep a session when some `cwd` in it is `<repo>`, sits under it, or is one of its worktrees. Confirm a worktree that still exists with `git -C <cwd> rev-parse --path-format=absolute --git-common-dir`. Accept a removed one when its path was `<repo>-<topic>` beside the main checkout, or under `<repo>/.claude/worktrees/`. Another repo can share the prefix, so check before accepting.

Order by file modification time, newest first.

## A named session

- **A session id** is the file name.
- **A branch** is the newest session of the repo whose `gitBranch` matches, leaving out the current session.
