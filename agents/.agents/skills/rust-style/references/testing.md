# Testing

Test through the module's public front door, with a real database and real parsing. Mock only true external boundaries.

## 1. Never weaken a check to make it pass

This is the best documented failure of agents writing Rust. When a test, snapshot, benchmark or lint fails, fix the code. Changing an assertion, accepting a snapshot, adding `#[ignore]`, loosening a tolerance or shrinking a benchmark needs the user's agreement first, unless the task itself changes that behaviour. In that case, name each changed expectation in the report.

## 2. See a regression test fail first

Run the new test without the fix and read the failure. A test that never failed proves nothing about the bug.

## 3. Integration over unit

- **HTTP**: send requests through the router with `tower::ServiceExt::oneshot`, so extractors, middleware and error mapping all run.
- **Database**: `#[sqlx::test]` gives each test its own migrated database. For rusqlite, run the production migrations on an in-memory or temporary database.
- **External APIs**: a local fake HTTP server. It tests the real client, timeouts and error handling included.
- **Unit tests**: for self-contained logic with real complexity, such as a parser, money arithmetic or a state machine. They sit in `mod tests` beside the code. Consider proptest when there is a round trip or an invariant.

Cover the main success, each error branch the code handles on purpose, and one case per boundary.

## 4. Assert the exact outcome

- Compare whole values with `assert_eq!`. Match the specific error variant, because `is_err()` passes for the wrong failure too.
- Write expected values as literals. A test that recomputes the answer with the code's own logic shares its bugs.
- Leave out tests of a derive, a constant or a dependency's documented behaviour.

## 5. Mechanics

- Tests use `unwrap()`, not `?`. The panic points at the failing line.
- A `#[track_caller] fn check(input, expected)` helper keeps many cases short and reports the right line.
- In a new crate, integration tests are modules of one binary at `tests/it/main.rs`. Each file directly under `tests/` is a separate binary that links the whole crate.
- Take the current time as an argument. For tokio timers, use `#[tokio::test(start_paused = true)]`. Wait on a signal or a join, never a fixed sleep.
