# Lint configuration

Config enforces what prose cannot. Use this block for a new crate. In an existing project, propose it as its own change, because it adds findings across old code.

## Cargo.toml

In a workspace, use `[workspace.lints.*]` in the root and add `[lints]` with `workspace = true` to every member. A member without it gets none of these.

```toml
[lints.rust]
unsafe_code = "forbid"

[lints.clippy]
pedantic = { level = "warn", priority = -1 }
missing_errors_doc = "allow"
missing_panics_doc = "allow"
must_use_candidate = "allow"

allow_attributes = "warn"
allow_attributes_without_reason = "warn"
dbg_macro = "warn"
mod_module_files = "warn"
print_stdout = "warn"
todo = "warn"
unimplemented = "warn"
unused_result_ok = "warn"
unwrap_used = "warn"
wildcard_enum_match_arm = "warn"
```

## clippy.toml

```toml
allow-dbg-in-tests = true
allow-print-in-tests = true
allow-unwrap-in-tests = true
excessive-nesting-threshold = 4
```

## Notes

- **Levels**: `warn` here and `-D warnings` in the gate. Half-finished work still compiles, and the gate still fails. Plain `cargo clippy` exits 0 on warnings, so a gate without `-D warnings` checks nothing.
- **Nesting threshold**: clippy counts the `impl` or `mod` block as a level. At 4 it flags three levels inside an `impl` and misses three levels in a free function. At 3 it would flag the two levels the house rule allows.
- **`expect_used` stays off**: `expect("why it holds")` is the intended way to state an invariant.
- **`unsafe_code`**: use `deny` instead of `forbid` only when the project has a justified `unsafe` block, because `forbid` cannot be overridden.
- **Helpers in `tests/`**: `allow-unwrap-in-tests` covers only test functions and `#[cfg(test)]` modules. Put `#![allow(clippy::unwrap_used, reason = "test helpers")]` at the top of the integration test binary.
- **CLIs that print**: one `#![allow(clippy::print_stdout, reason = "CLI output")]` at the top of the binary.
- **Project rules**: `disallowed-methods` in `clippy.toml` can ban a path with a reason. Good candidates are `tokio::spawn` where durable work has a jobs table, and `tokio::sync::mpsc::unbounded_channel`.
