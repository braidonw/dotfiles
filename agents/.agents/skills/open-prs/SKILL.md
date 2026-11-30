---
name: open-prs
description: Push a branch or a stack and open GitHub's prefilled new-PR page for each, ready for the user to review and create.
disable-model-invocation: true
---

The user creates every PR by hand. This skill does everything up to the Create button: push, then one browser tab per branch with base, title and body filled in, then links the stack once the PRs exist.

## PR files

One markdown file per branch. The body is the `pr-description` text.

```markdown
---
branch: braidon/product-123-2-fund-list
base: braidon/product-123-1-catalogue
title: Add the prominence fund list page
---
<pr-description text>
```

`stacked-delivery` writes these beside its handover doc. For a single branch with no file, write one from the PR description drafted in this conversation, with `base: main`.

## Steps

1. **Order.** List the files bottom of the stack first. The bottom base is `main` and every other base is the branch below it. When the stack is registered, `gh stack view --json` must agree. Done when every base is either `main` or the previous branch.
2. **Final bodies.** Read the repo's PR template (`.github/pull_request_template.md`, or the same name at the root or under `docs/`). Fill it, dropping its HTML comments:
   - The description goes under the overview heading, without its ticket line.
   - The screenshot table goes under the screenshots heading. Leave that heading empty when there is none.
   - The references line takes the ticket. A stack sharing one ticket gets `Closes: PRODUCT-123` on the top PR and `Part of PRODUCT-123` on the others, so Linear closes the ticket only when the last PR merges. A ticket per branch gets `Closes:` on each.
   With no template, the description is the body as is. Write each final file, front matter unchanged, to a scratch folder outside the repo.
3. **Confirm.** Show each branch, its base and its title, and ask once whether to push and open them. Stop on anything but a yes.
4. **Push.** A registered stack runs `gh stack push`. Otherwise `git push -u origin <branch>` per branch, bottom first. A rejected push stops the skill with the git output.
5. **Open.** Run `python3 scripts/open_pr_tabs.py <final files, bottom first>` from the repo root, with the script path resolved from this skill's folder. In `supersimplesuper/code` the script also assigns `braidonw` on the page. A line reading `title only` means the body made the URL too long. Copy that body without its front matter to the clipboard with `pbcopy` and tell the user which tab it belongs to. With several, do one at a time on the user's word.
6. **Link.** Tell the user to create the PRs in the tabs and say when they are done. Then run `gh pr list --head <branch> --state open --json number,url,baseRefName` per branch. Done when every branch has one open PR on its expected base. For two or more branches, run `gh stack link <branches, bottom first>` only after that check, because it creates a PR for any branch that has none. Report each PR URL.
