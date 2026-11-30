---
name: pr-description
description: "Write a PR description, PR body, or PR summary. Use whenever you draft the text a reviewer reads first: a new PR, a rewritten description, a stacked-delivery handover, or a 'summarise this branch as a PR' ask."
---

A PR description is the reviewer's way in. It tells them what problem the change solves and where to look, fast. The diff carries the detail.

## Template

```markdown
PRODUCT-123

<stacked PRs only: Stack: paragraph>

<one or two sentences: the problem, then what the change does about it>

<optional: one visual>

What changed:

- <plain-language change>
- <plain-language change>

<optional: screenshots>
Screenshots:

| Page | Desktop | Mobile |
| --- | --- | --- |
| <page in domain words> | [drop <file name>] | [drop <file name>] |
```

- The ticket line appears only when there is a ticket. Take it from the branch name or the conversation.
- `What changed:` bullets are one line each and describe behaviour in plain terms.
- `Screenshots:` appears only when `ui-check` captured pages. See _Screenshots_.
- `Stack:` appears only on a PR that is part of a stack. See _Stacked PRs_.
- Nothing follows the template. There is no notes section. Review order, mechanism, follow-ups and out-of-scope lists stay out. When the user needs to know something the reviewer does not, such as a named reviewer or a rollout step, say it in the reply to the user.

Skip all preamble and keep prose brief. Use the domain vocabulary from this repo's glossary, located per `~/.agents/skills/setup-braidon-skills/locate.md`.

Name things by what they do, never by where they live. File paths, module names, function names and line numbers stay out, and nothing gets backticks. The diff already carries those identifiers, and prose that repeats them goes stale on the next rename. Leave out test-plan sections, exhaustive change lists and attribution footers.

Depth belongs in the review conversation. Leave mechanism out and let the reviewer ask.

## Stacked PRs

GitHub's stack view already lists the PRs and links between them. What a reviewer of one small PR lacks is why the whole stack exists. Every PR in a stack opens with a `Stack:` paragraph:

```markdown
Stack: <one or two sentences: the overall problem and the end state the whole stack reaches>. Part <N> of <M>. <one sentence: what this PR adds, and what the other parts add>.
```

- The first one or two sentences are identical in every PR of the stack. Write them once and reuse them.
- Only the last sentence changes per PR. Name the other parts by what they do, not by branch or PR number.
- The rest of the description covers this PR alone.

## Visual

Add one visual when it shows the change faster than prose. A small change needs none. Pick the smallest view that makes the key point clear, and place it right after the sentences it supports. Label its nodes with domain words, not identifiers, so the rule above still holds.

- Logic or an algorithm as pseudocode:

```text
on nomination
  if the member already has a stapled fund
    keep it
  otherwise
    use the employer default
```

- Runtime control flow as a call tree:

```text
employer submits onboarding
  create session
    record employer details
    request stapling
  send to fund selection
```

- UI structure as a component tree, showing the state and boundaries that matter:

```text
fund selection page
  live fund search
  fund card
    promoted badge
```

- Interaction or data flow between parts with Mermaid:

```mermaid
sequenceDiagram
    participant Employer
    participant SuperAPI
    participant ATO
    Employer->>SuperAPI: submit employee
    SuperAPI->>ATO: stapling request
    ATO-->>SuperAPI: stapled fund
```

- A `diff` sketch when the point is what changes and the surrounding shape already exists. Match the sketch to the topic.

For a call-tree change:

```diff
 employer submits onboarding
   create session
     record employer details
+    check ABN status
     request stapling
   send to fund selection
```

For a state or control-flow change:

```diff
 on save
-  write content
+  if content is unchanged
+    return the cached result
+  write new content
+  clear the cache
```

Keep only the steps, states and boundaries the reviewer needs to follow the change.

## Screenshots

When the branch touches UI and the repo has ui-check notes (located per `~/.agents/skills/setup-braidon-skills/locate.md`), take screenshots of the branch before drafting. Run the `ui-check` skill in capture mode through a sub-agent, which keeps the browser output out of this context, and pass it the branch's diff command.

Build the `Screenshots:` table from its list. Each page gets one row, labelled in domain words, with a desktop cell and a mobile cell. Each cell is a slot, `[drop <file name>]`. A page with no mobile shot leaves its mobile cell empty. When `ui-check` skips, leave the block out and give its reason in the reply.

The reply to the user names the screenshot folder and says to drag each file onto its slot in GitHub's editor. When a `write` agent drafts the description, pass it the screenshot list as a fact.

## Merge danger

When the change is a one-way door, end the opening paragraph with one sentence naming it and its blast radius. A one-way door is a change a revert cannot undo: a migration that drops or rewrites data, a backfill, a destructive operation, a change to a public API or webhook contract, or a message already sent to an external party. Skip the sentence for two-way doors, since a cheap revert is the default and needs no mention.
