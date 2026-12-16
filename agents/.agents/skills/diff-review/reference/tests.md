# Tests baseline

Judge from the diff alone, without booting the project. Flake is a pattern in the test source. Coverage is a map from each new behaviour to the test that exercises it. Every item is a judgement call, and a documented repo standard overrides it.

For Elixir, read `~/.agents/skills/elixir-style/references/testing.md` first. It owns what good coverage and good assertions look like, and it wins where the two disagree. The items below are written for ExUnit, and the names carry to other stacks.

## Flake

A result that depends on timing, order or state the test does not control:

- **Sleep-based synchronisation**: `Process.sleep` waiting for asynchronous work. → `assert_receive`, a bounded poll, or make the work synchronous under test.
- **Wall-clock dependence**: `DateTime.utc_now()` compared with a literal, or a result that changes at midnight or month end. → inject the clock, or derive the expectation from the same `now` the code uses.
- **Ordering assumption**: asserting a list from a query with no `order_by`, or from a map. → add `order_by`, or sort before asserting.
- **Shared mutable state**: a named process, ETS table or application env changed without cleanup, or a fixed value in a unique field. → unique values per test, `start_supervised`, `on_exit`.
- **Unseeded randomness** the assertion depends on. → fixed values, or a property test where the range is the point.
- **`async: true` on a module that mutates a shared resource.** → remove the shared mutation, or `async: false` with a comment naming what is shared.

## Coverage

New behaviour the tests do not observe:

- **Untested public function**: new or changed, with no test that reaches it. → a test through the context's public function.
- **Untested branch or error path.** → one test per path.
- **Assertion-free test**: runs the code and asserts nothing about its effect. → assert the observable outcome.
- **Tautological assertion**: the expected value is computed the way the code computes it. → a literal from the spec or a worked example.
- **Deleted or weakened test** with no replacement in the diff. → restore it, or record why the behaviour left.

## Cost

A test that costs more than the behaviour needs:

- **`async: false`, or no `async`, with no comment naming what prevents it.** → `async: true`, or the comment.
- **Heavier seam than needed**: a browser or LiveView test for logic the context test can observe, or a database test for a pure function. → the cheapest seam that still goes through a public function.
- **Real network or sleep in the test path.** → a fake at the boundary.
- **Heavy setup repeated per test**, or a hundred rows to test one. → a factory sized to the assertion.
