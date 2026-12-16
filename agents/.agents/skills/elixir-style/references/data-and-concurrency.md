# Data and concurrency

What goes wrong when stored rows, concurrent writers, deploys and long-lived pages meet the code. The examples are Ecto, Postgres and LiveView. The names of the concerns carry to other stacks.

Each item reads *what it is* → *how to fix*. Where the project runs its own tooling for a concern, the tooling wins.

## Table of contents

1. Concurrent writers
2. Transactions and side effects
3. Migration safety
4. Migration rollback
5. Retired values
6. Query performance
7. LiveView state

---

## 1. Concurrent writers

Read every write path as if two actors hit the same row at once, each holding the struct it loaded earlier. The second actor can be another tab, another person, or a background job.

**The stored row decides:**

- **Stale-struct guard**: a state check (published? closed? still a draft?) reads the struct the caller passed in. → re-read the row under a lock inside the transaction, or fold the check into a conditional update.
- **Repeatable one-shot transition**: a transition meant to happen once (close, publish, approve) runs again and overwrites the first timestamp. → `update_all` with `where: is_nil(...)`, and return an error when no row matched.
- **Read-modify-write without a lock**: a value is read, changed in Elixir and written back, so a concurrent change is lost. → read with `lock: "FOR UPDATE"` and write inside one `Repo.transact`, or use an atomic `update_all`. A row lock ends with its transaction.
- **Unguarded concurrent edits**: two people can edit the same record, with no `lock_version` and no stated choice. → `Ecto.Changeset.optimistic_lock/3`, or a comment recording last-write-wins as deliberate.
- **Job acts on a stale read**: a job reads a row early, a person changes it while the job runs, and the job acts on the old value. → make the decision and its write one atomic step against the stored row. For a side effect that cannot be undone, such as a sent message, claim the row before the side effect runs. Queuing a follow-up job does not undo what the stale one did.
- **Job uniqueness drops a save**: a `unique` rule discards a new job because one is already executing, so a save made during the run never gets its own. → leave `executing` out of the unique states, or schedule a follow-up on conflict. Uniqueness controls inserting, not running, so without `executing` two runs can overlap. Make the worker safe for that, or have it claim the row atomically first, where a job that loses the claim snoozes or retries so the newer save still gets its run. A queue limit does not serialise it, because Oban's limits are per node. Only Oban Pro's `global_limit` spans the cluster.

**The losing tab recovers:**

- **Unhandled conflict**: the context now returns an error the LiveView never saw before, and its match crashes. → handle every error the context can return, and say what happened.
- **Stale assigns after a conflict**: a flash appears but the page still offers buttons for a state that no longer exists. → reload the record when a conflict comes back.
- **Other viewers never hear**: the transition sends no PubSub broadcast, or a page showing the record never subscribes. → broadcast on the transition, and subscribe where it is shown.

**The test** is a stale struct. Load the struct, change the row underneath it, call the function, and assert the error. A real two-process race is costly under the SQL sandbox, so this is the cheap proxy.

## 2. Transactions and side effects

- **Dependent writes with no transaction**: a failure midway leaves partial state. → `Repo.transact`.
- **External side effect inside a transaction**: an email or HTTP call cannot be recalled by a later rollback, and it holds locks while it waits. → run it after commit, or enqueue an Oban job that does it.
- **Oban jobs are the exception.** Enqueue them inside the transaction through the same repo. The job is a row, so it rolls back with the data and is never lost between commit and enqueue.

## 3. Migration safety

Skip this section when the project runs `excellent_migrations` or equivalent Credo checks.

- **Non-concurrent index**: `create index` blocks writes for the whole build. → `concurrently: true` with `@disable_ddl_transaction true`, plus the lock advice below.
- **Migration lock held by a long migration**: Ecto locks `schema_migrations` while a migration runs, which blocks a concurrent index build and is held through a long backfill. → set `migration_lock: :pg_advisory_lock` on the repo, or `@disable_migration_lock true` when only one node ever runs migrations.
- **`NOT NULL` on an existing column**: a full scan under an exclusive lock. → backfill, add `CHECK (col IS NOT NULL)` with `validate: false`, validate it in a later migration, then set `NOT NULL` and drop the check. Postgres 12 and later skips the scan when a validated check proves it.
- **Foreign key or check constraint validated in place**: the validation scans and locks the table. → add with `validate: false`, validate in a later migration.
- **Rename or drop while old code still runs**: the running version breaks as soon as the schema changes. → rename in the schema only with `source:`, or add, backfill and drop across deploys. Drop a column only after it has left the Ecto schema.
- **Column type change**: usually rewrites the table. → new column, write both, backfill, switch reads, drop the old one.
- **Backfill in the migration transaction, or unthrottled**: holds row locks throughout, or spikes the database. → its own file with `@disable_ddl_transaction true` and the lock advice above, in keyset batches with a pause between them.
- **Live schema module in a data migration**: the schema drifts from the table and breaks later runs. → raw SQL, or a snapshot schema inside the migration.
- **`json` column**: has no equality operator, which breaks `DISTINCT`. → `jsonb`.

## 4. Migration rollback

Safety tooling rarely checks this, so it applies even when section 3 is skipped. A `change` migration hides an irreversible step until someone rolls back.

- **`execute/1` inside `change`**. → `execute/2` with the down SQL, or `up` and `down`.
- **`remove` with no type inside `change`**. → `remove :field, :type, opts`.
- **`modify` with no `:from` inside `change`**. → `modify :field, :new_type, from: :old_type`.
- **`drop table(...)` inside `change`**. → `up` and `down`, with `down` recreating the table.
- **`down` that does not undo all of `up`**. → make it the exact mirror.
- **A step that truly cannot be undone**, such as dropping a column that holds data. → a `down` that raises `Ecto.MigrationError` with the reason.

## 5. Retired values

Removing or renaming a value in an allowed list leaves every stored row that holds it in place, and no migration tool checks for it. An allowed list is an `Ecto.Enum` `values:`, a `validate_inclusion` list, an `in` guard over literals, a module attribute feeding any of those, a check constraint, or a Postgres enum. A rename counts. Skip lists that are never stored (filters, params schemas, form-only embedded schemas) and lists of field names such as `@required_fields`.

What breaks for a row that still holds the value:

- **Load**: `Ecto.Enum` raises, so every query that loads the row fails.
- **Match**: a `case` or function head with no clause for it raises. We ban catch-alls on our own enums, so this is the normal outcome here.
- **Meaning**: labels fall back to the raw value, permission predicates stop matching, and filters can no longer select the row.
- **Edit**: a picker that no longer offers the value submits another one, so an unrelated save changes the field silently.
- **Deploy**: narrowing a check constraint or Postgres enum aborts while any row holds the value. Old nodes also keep writing it during the rollout.

**Fix with a staged removal**, one deploy each:

0. For a rename only, add the new value and its label, so every node can load it before any node writes it.
1. Stop new writes on every path. Keep the value in the allowed list, and keep it selectable on a record that already holds it.
2. Migrate the stored rows.
3. Remove the value from the list. Keep its label wherever audit history stores it.

The alternative is an accepted risk, recorded in the spec, a commit message or the PR body with a count of the rows that hold the value. A crash cannot be accepted this way, because old nodes still write the value during the rollout even when the count is zero.

## 6. Query performance

- **N+1**: see "Watch for N+1s" in `correctness-and-architecture.md`, section 6.
- **Unbounded query**: a whole table loaded, or a list with no `limit`. → paginate or cap.
- **New frequent query with no supporting index.** → add the index, concurrently.

## 7. LiveView state

Each LiveView process holds its assigns for as long as the page stays open, so the cost multiplies by connected users. Judge an assign from both ends. Read the query that builds it and the template that renders it.

- **Full struct where the template reads a few fields.** → select a small map of those fields. `select: struct(...)` leaves the rest `nil`, so a later read renders blank instead of failing.
- **Growing list that should be a stream.** → `stream/3`, unless the server needs the list again for a count, a select-all or a filter.
- **Data the page could fetch again**: picker options, search results or a detail record kept after the interaction ends. → clear the assign, and fetch when the interaction restarts.
- **Sensitive fields the page never renders**: encrypted columns, TFNs, PII or third-party payloads riding along in an assign. → select only what the page renders.
