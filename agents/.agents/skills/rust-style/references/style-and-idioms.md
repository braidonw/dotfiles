# Rust style and idioms

Each rule carries its rationale. Apply the reasoning, not the letter. Where a rule names a lint, `lints.md` turns it on.

## Table of contents

Errors and panics

1. A panic means a bug. Everything else is a `Result`
2. `expect` says why it holds
3. Error enums per operation, `anyhow` at the top
4. Keep the source error and add context where it crosses a step
5. Display one layer, log the whole chain once
6. Every discarded error has a written reason

Control flow

7. Name every variant of your own enums
8. Make the check produce the value
9. Two levels of nesting, not three
10. Push conditions up to the caller
11. A block before a single-caller helper

Types

12. One enum for linked flags and options
13. A newtype enforces something
14. Destructure when every field needs a decision
15. Concrete type, then enum, then generic, then `dyn`
16. Units in types, checked conversions
17. Copies of large values need a reason

Modules and meaning

18. Private by default, one path to each item
19. File and crate layout
20. Suppress a lint with `#[expect]` and a reason
21. Code that compiles but means something else
22. Current Rust

---

## 1. A panic means a bug. Everything else is a `Result`

Ask one question. If this fires, does someone have to change the code? If yes, panic. If no, return a `Result`.

| Situation | Use |
| --- | --- |
| Network, database, file system, timeout | `Result`, passed up with `?` and context |
| User, request, file or environment input | `Result`. Never index, slice or `unwrap` it |
| An invariant this module guarantees | `expect("why it holds")` |
| A caller broke a documented precondition | `assert!` with a message and a `# Panics` doc. A type that prevents it is better |
| A match arm that logic rules out | `unreachable!("why")`. First try to change the type so the arm disappears |
| Bad config or a missing migration at startup | `Err` from `main` with context |
| A stored row that breaks your own rules | `Result`, logged loudly. One bad row must not take other work down |

A panic ends the task, poisons any held `std` mutex, and disappears if the `JoinHandle` was dropped. With `panic = "abort"` it ends the process.

## 2. `expect` says why it holds

Write the reason the value must be there, not what went wrong. `expect("failed to get block")` says nothing. Use `unwrap()` only in tests. Lint: `unwrap_used`.

An error variant that only a bug can trigger is the same mistake from the other side. The caller has to handle something it can do nothing about.

```rust
// Bad. Every caller now handles a case that cannot happen
let last = name.rsplit('.').next().ok_or(AppError::Internal("no parts".into()))?;

// Good
let last = name.rsplit('.').next().expect("rsplit always yields at least one item");
```

## 3. Error enums per operation, `anyhow` at the top

Choose by what the caller does with the failure.

- **The caller branches on it**: return a `thiserror` enum scoped to the operation, with variants named for the outcome. It lives in the same module as the function that returns it. A crate-wide enum tells every caller about failures that cannot happen to it, which pushes them back to a wildcard arm.
- **The caller only reports it**: return `anyhow::Result` with context. This is the normal case in CLIs, `main` and one-off binaries.
- **Both**: give the domain enum one opaque variant, `#[error(transparent)] Unexpected(#[from] anyhow::Error)`. An outcome that some caller would act on gets its own name instead.

Error types are never `String`. A string cannot be matched, and it loses the source.

## 4. Keep the source error and add context where it crosses a step

A blanket `#[from] std::io::Error` produces "an I/O error occurred" and hides which file and which step. Map into a variant that carries the path or id, or use `.with_context(...)`. Keep `#[from]` for variants whose name already tells the full story.

```rust
// Bad. Which file, while doing what?
#[error("an I/O error occurred")]
Io(#[from] std::io::Error),

// Good
#[error("cannot read config {path}")]
ReadConfig { path: PathBuf, source: std::io::Error },
```

Write the `map_err` inline at the call. A one-line mapper function only hides it. Branch on variants or error codes, never on message text.

## 5. Display one layer, log the whole chain once

The `#[error("...")]` text describes its own layer and leaves the source out, or chain printers repeat it. Messages are lower case with no trailing full stop.

Log an error once, where it is handled. A function that returns the error does not also log it. The log line prints the whole chain. `{err:#}` does that for `anyhow::Error` only. For a `thiserror` type it silently prints the outer layer, so walk `source()` or convert to `anyhow` first.

## 6. Every discarded error has a written reason

Default clippy accepts all of these, and each can swallow a failure: `let _ = f()`, `.ok()`, `.unwrap_or_default()` and `.unwrap_or(x)` on a `Result`, `filter_map(Result::ok)`, `map_err(|_| ...)`, and `if let Ok(x)` with no `else`.

Propagate the error, or ignore the one variant you expect and propagate the rest. When discarding really is right, such as a send to a receiver that has gone away, put a one-line comment beside it with the reason.

A fallback value is a decision too. Never turn a failed lookup or parse into an empty string, a zero or a "success" state.

## 7. Name every variant of your own enums

List the variants and group those that share an arm with `|`. The compiler then points at every site that must react to a new variant. A `_ =>` arm throws that away. `matches!` has the same problem, and default clippy suggests it for the bad form below, so list the variants instead. Lint: `wildcard_enum_match_arm`.

```rust
// Bad. A new Status::Paused silently becomes "not billable"
match status {
    Status::Active => true,
    _ => false,
}

// Good
match status {
    Status::Active => true,
    Status::Cancelled | Status::Expired => false,
}
```

Strings, integers and foreign `#[non_exhaustive]` enums need a wildcard. That arm returns an error, not a default.

## 8. Make the check produce the value

A check followed by an index or `expect` drifts apart under change. Use `let ... else`, a slice pattern or a function that returns the proven value.

```rust
// Bad. Nothing ties the index to the check
if rows.len() == 1 {
    return Ok(&rows[0]);
}

// Good
match rows {
    [row] => Ok(row),
    [] => Err(LookupError::NotFound),
    [_, _, ..] => Err(LookupError::Ambiguous { count: rows.len() }),
}
```

The file system version is `path.exists()` followed by an open. Open it and handle the error.

## 9. Two levels of nesting, not three

One `match` inside another is fine when it keeps a short chain readable in one place. At three, flatten with `?`, `let ... else`, let chains or an extracted function that does real work. Lint: `excessive_nesting`.

Use `for` when there is state or branching. Use an iterator chain when it is short.

## 10. Push conditions up to the caller

A function that takes `Option<T>` and returns early on `None` should take `T`. A function that starts with `if !enabled { return }` should be called conditionally. Branching then sits in one place and the helpers run straight through.

## 11. A block before a single-caller helper

`let request = { ... };` names the step, contains the `mut` and keeps the context in view. Extract a function when the code is reused, needs its own `?` or `return`, would be a third nesting level, or has a name that makes the caller easier to read. The same test applies to a trait, wrapper or type alias with one use.

## 12. One enum for linked flags and options

`ssl: bool` beside `cert: Option<PathBuf>` allows a state that cannot work. `enum Tls { Off, On { cert: PathBuf } }` does not. At call sites, `render(true, None)` says nothing, so prefer an enum or two functions over a flag that forks behaviour.

## 13. A newtype enforces something

Validate once at the boundary, in a fallible constructor on a type with a private field, and pass that type inward. A newtype with a public field or an infallible `From<String>` enforces nothing. Serde skips the constructor unless you add `#[serde(try_from = "String")]`.

Add one when the value has an invariant, or when two values of the same primitive type travel together and could be swapped. Leave other strings and integers plain. Newtypes on everything, with getters and conversions, are noise.

## 14. Destructure when every field needs a decision

In hand-written `Debug`, `PartialEq`, redaction, merge and row-mapping code, bind all the fields and leave out `..`. Adding a field then breaks the build at the place that must decide about it.

```rust
let Self { host, user, password: _ } = self;
```

Types that hold secrets need this `Debug`, because the derived one prints tokens into logs.

## 15. Concrete type, then enum, then generic, then `dyn`

Start with a concrete type. Closed variation is an enum. Reach for a generic or `dyn` only when real, open variation exists today.

A trait with one implementation is not a seam yet, and "for testing" does not change that. Pass the concrete pool and test against a real database. Add a trait only at a true external boundary that a local fake server cannot stand in for.

## 16. Units in types, checked conversions

- **Time**: `timeout: Duration`, not `timeout_ms: u64`. Where a bare number is unavoidable (serde, env, CLI flags, database columns), keep the unit in the name and convert at once.
- **Money**: integer cents, in a newtype or with `_cents` in the name.
- **Numeric conversion**: `From` where it cannot fail and `try_from` where it can. `300u32 as u8` is 44 with no warning.

## 17. Copies of large values need a reason

Cloning an `Arc`, an id or a short string is fine, and is often clearer than a lifetime. Look hard at a copy of something large or on a hot path: a whole buffer per read, an AST per cache hit, a collection cloned so it can be iterated. These pass every test and cost orders of magnitude. Borrow, take ownership, or share through `Arc`.

When the borrow checker objects, work out who should own the value. The compiler's `.clone()` hint is often a workaround for the wrong owner.

## 18. Private by default, one path to each item

Use private, then `pub(crate)`, then `pub`. Privacy is what makes a deep module enforceable. The module named after a domain is its front door, and outside code goes through it. In a library crate an unused `pub` item is never reported as dead code, so needless `pub` hides leftovers.

When you move an item, update its callers and leave no re-export behind. Give a type public fields when it has no invariant, and private fields with the methods callers need when it does.

Before adding a type or helper, search for one that already covers the concept. Two structs for the same thing, each added so its own file compiles, is a recurring agent mistake.

## 19. File and crate layout

- **Module files**: `foo.rs` beside `foo/`, not `foo/mod.rs`. Lint: `mod_module_files`.
- **Crates**: one crate, as a library with a thin `main.rs`, until there is a second independent binary or a measured compile-time problem.
- **Inside a file**: public items first, helpers below. Imports at the top, not inside functions.
- **Errors**: beside the function that returns them, not in an `errors.rs` drawer.

## 20. Suppress a lint with `#[expect]` and a reason

First try to fix the code. Delete dead code instead of silencing the warning. When the lint is wrong here, use `#[expect(clippy::name, reason = "...")]` on the smallest item. It warns once the suppression is no longer needed, and `#[allow]` never does. Lints: `allow_attributes`, `allow_attributes_without_reason`.

Application code has no `unsafe`. If a task seems to need it, stop and ask. A safe function wrapped around unsound `unsafe` is worse than a visible `unsafe fn`.

## 21. Code that compiles but means something else

Check for these when finishing a change:

- **Side effects inside `debug_assert!`**: release builds remove the whole expression. Run the effect first, then assert on its result.
- **Integer ids or counts typed as `f64`** at a JSON boundary.
- **A limit of zero that does nothing**: `concurrency(0)` should be rejected, for example with `NonZeroUsize`.
- **Comparing strings** where the data already has a typed field or enum for the same fact.
- **A placeholder constant or stubbed branch**: finish it or report it. If a workaround needs a paragraph to justify it, the code is wrong.

## 22. Current Rust

Edition 2024 has changed advice that is still common:

- Let chains replace nested `if let`. Guards can bind with `if let` too.
- `std::sync::LazyLock` and `OnceLock` replace `lazy_static` and `once_cell`.
- `async fn` works in traits. `#[async_trait]` is needed only for `dyn` use.
- `std::env::set_var` is `unsafe`. Pass configuration as arguments instead.
