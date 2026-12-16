# Async code and services

Everything here compiles when it is wrong. A synchronous CLI avoids all of it, so add tokio only when the program needs concurrency.

## Table of contents

1. Cancellation
2. Every task has an owner
3. Shutdown
4. Locks
5. Blocking work
6. Bound everything that can grow
7. axum handlers and errors
8. SQL
9. Tauri commands

---

## 1. Cancellation

A future can be dropped at any `.await`, and the code after that point never runs. `select!`, `timeout`, `try_join!`, `abort` and an HTTP client disconnecting all do this.

- **At each `.await`, ask what is half done if the function stops here.** If the answer is bad, put the steps in one database transaction, or run them in a task that a disconnect cannot drop.
- **`select!` in a loop takes only cancel-safe branches.** `recv`, `accept` and `changed` are safe. `read_exact`, `read_to_end`, `write_all` and `send` can lose data. For a channel, await `reserve()` and send on the permit. Create a long future outside the loop, pin it and poll `&mut fut`.
- **`try_join!` drops its siblings on the first error.** Use `join!` and check each result when every branch must finish.

## 2. Every task has an owner

A panic inside `tokio::spawn` becomes a `JoinError` that nobody sees if the handle is dropped. Dropping the handle does not stop the task either.

- Each spawned task has an owner that awaits it and handles both the `JoinError` and the task's own error.
- `join_next().await` returns a nested result. Discarding it lets a run report success after a task panicked.

```rust
// Bad. A panicked or failed task vanishes
while tasks.join_next().await.is_some() {}

// Good
while let Some(joined) = tasks.join_next().await {
    joined.context("worker panicked")??;
}
```

- `JoinSet` aborts its tasks when dropped. `TaskTracker` does not. Choose on purpose.
- Work that must survive a restart goes in the database, not in a task.
- A task is for concurrency or for owning a resource. Stateless logic is a plain function.

## 3. Shutdown

Detect SIGTERM and Ctrl-C, tell every task through a `CancellationToken`, then wait for them with a deadline. Signal tasks instead of calling `abort`, which stops them at an arbitrary `.await`. axum's `with_graceful_shutdown` waits for open requests and knows nothing about tasks you spawned.

## 4. Locks

Use `std::sync::Mutex` inside a struct, and lock it only in non-async methods. A guard then cannot reach an `.await`. For a shared connection or socket, use a task that owns it and a bounded channel.

- Scope a guard with a block. `drop(guard)` before an `.await` still fails the `Send` check.
- A lock taken in a `match` scrutinee is held for every arm. Bind the value first.

## 5. Blocking work

Code between two `.await`s should run for no more than about 100 microseconds. rusqlite, `std::fs`, password hashing, compression and large JSON all exceed that.

- **Blocking I/O**: `spawn_blocking`.
- **Heavy CPU work**: rayon, or `spawn_blocking` behind a semaphore.
- **A loop that runs forever**: its own thread.

A `spawn_blocking` closure cannot be cancelled once it starts. A `timeout` around it returns while the work carries on.

## 6. Bound everything that can grow

Nothing here has a useful limit unless you set one. Give each limit a one-line comment saying why that value.

- **Channels**: bounded, with a decision about what happens when full. `send().await` pushes back and `try_send` rejects.
- **Fan-out**: `buffer_unordered(n)` or a semaphore. A loop of `tokio::spawn` over input is an unbounded queue.
- **reqwest**: no total or connect timeout by default. Set both on one shared client.
- **Database pool**: set `max_connections` and `acquire_timeout`.
- **Requests**: a tower-http `TimeoutLayer` on the router. It drops the handler, so section 1 applies.
- **Bodies**: axum caps `Bytes`-based extractors at 2 MB. Set a smaller cap where you know the size.
- **Retries**: a ceiling and a backoff.

## 7. axum handlers and errors

Handlers are thin. Parse the input, call one domain function, build the response.

- One error type implements `IntoResponse`, and it lives in the HTTP layer. Domain functions return domain errors and never a `StatusCode`.
- Map each domain variant to a status by name, so a new failure forces a decision.
- A 5xx body is generic. The detail goes to the log with the whole chain.
- Keep `panic = "unwind"` for services. `abort` drops every request in flight.

## 8. SQL

- **Home**: queries are named functions in the module that owns the table. Handlers, commands and jobs call those functions.
- **Input**: bind every value. Never build SQL from input with `format!`.
- **Compile-time checks**: follow the project on `query!` or the runtime API. With the runtime API, every query runs in a test against a migrated database.
- **Transactions**: the public function that owns the operation owns the transaction. Inner functions take `&mut SqliteConnection` or `&mut PgConnection`. Returning early with `?` is safe, because dropping the transaction rolls it back.
- **External calls**: none while a transaction is open. It would hold a connection and locks for someone else's latency.
- **Presence**: `fetch_one` when the row must exist, and `fetch_optional` when absence is an outcome. A `NOT NULL` column maps to `T`, never `Option<T>`.
- **Constraints**: let the database enforce uniqueness. Turn the violation you expect into a domain variant in the query function and pass the rest on.
- **Round trips**: one query beats a query per row.

## 9. Tauri commands

- A command returns `Result<T, E>` where `E` is one serialisable error type. The user sees nothing when a command panics.
- Commands are the boundary, like handlers. Keep typed errors until here, then log the chain and send the frontend something it can act on.
- A non-async command runs on the main thread and freezes the window while it works. Make slow commands async, and apply section 5 inside them.
