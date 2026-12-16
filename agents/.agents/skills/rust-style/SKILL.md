---
name: rust-style
description: >-
  House rules for WRITING Rust. Load this BEFORE writing, editing or
  refactoring any Rust code (.rs, Cargo.toml, clippy.toml), even for small
  edits and even when the user never says "Rust": CLIs, axum and tokio
  services, sqlx or rusqlite code, Tauri backends, tests, and lint setup for a
  new crate.
---

# Rust Style

The single source of truth for how Rust gets written across this user's projects. The expensive mistakes in agent-written Rust are the ones that compile, so these rules spend their words on what the compiler, rustfmt and default clippy let through.

## How to use

1. Read `references/style-and-idioms.md` before writing any Rust. Read the others when the work touches their area.
2. Project conventions win. Read the project's CLAUDE.md or AGENTS.md and match the code around you. An existing `mod.rs` tree or crate-wide error type stays as it is unless the task is to change it.
3. Apply the rules to the code you write or change. Leave untouched code alone, and mention a problem there instead of fixing it.
4. These are judgement calls with a rationale, not a linter. When a rule makes a specific spot worse, deviate and say why.

## Reference files

- `references/style-and-idioms.md`: panics and errors, control flow, types, modules, code that compiles but means something else. Read this for any Rust work.
- `references/async-and-services.md`: cancellation, tasks, locks, blocking work, bounds, axum, SQL, Tauri commands. Read this before writing an `async fn`, an HTTP handler, a query or a Tauri command.
- `references/testing.md`: what a test must prove, where it lives, and never weakening a check. Read this before adding or changing a test.
- `references/lints.md`: the `[lints]` block and `clippy.toml`. Read this when creating a crate or changing lint config.

## Elixir rules that do not carry over

- **Let it crash**: nothing restarts a panicked task. Return errors with `?` to a boundary that logs and answers.
- **The `!` suffix**: document `# Panics` instead.
- **No `is_` prefix**: Rust predicates do start with `is_` or `has_`.
- **`maybe_` names**: move the condition to the caller instead.

## Done means

Use the project's own gate (`just check` or similar) when it has one. Otherwise all three pass, with the output read:

```sh
cargo fmt --all
cargo clippy --workspace --all-targets --all-features -- -D warnings
cargo test --workspace -q
```

Drop `--all-features` only when the crate's features are mutually exclusive. Without it, feature-gated examples and tests can fail to compile unseen.

To check a dependency's API, read its source in `~/.cargo/registry/src/*/<crate>-<version>/`. It matches `Cargo.lock`, and memory may not.
