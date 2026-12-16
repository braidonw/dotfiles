# Simplification baseline

One question and no other. Is there less code that does the same job? Whether the code is wrong, idiomatic, conformant or fast belongs to other axes.

Scope is the diff, plus existing code whose simplification the diff *created*. A helper that had two callers and has one now because the diff removed the other is in scope. A messy module the diff merely sits beside is not.

Each item reads *what it is* → *what to remove*:

- **Single-caller indirection**: a private function, wrapper, module, or params struct with one caller and no meaning of its own. → inline it into the caller.
- **Unnecessary error handling**: a branch for an error that cannot happen, a defensive nil check on a value a contract guarantees, an error mapped to itself. → delete the branch, take the bang variant, let it crash.
- **Dead on arrival**: a clause, branch, or function no path reaches after this change. → delete it.
- **Ceremony**: an option, parameter, or default that carries the same value at every call site. → drop the parameter, hard-code the value.
- **Verbose control flow**: a `case`, `cond`, or `if` chain that collapses to a pattern match or a lookup with no loss of clarity. → collapse it.
- **Redundant binding**: a name bound once and used once on the next line. → inline the expression.
- **Reimplemented stdlib or framework**: hand-rolled what the standard library, the ORM, or the framework already does. → call the existing function.
- **Platform already does it**: app code or a new dependency doing what the platform provides (a database constraint, a unique index, a framework feature, a few lines in place of a package). → use the platform feature, drop the dependency.
- **Reinvented in-repo**: the diff builds something this codebase already provides. → call what exists. Search for it and cite it by name, or stay quiet. An uncited hunch that "a helper probably exists" is worse than no finding.
- **Test verbosity**: setup repeated across cases, mocking past the boundary under test, assertions that only restate the factory. Test files are in scope for every item above too.

Three rules bind the catalog:

- **Clarity outranks brevity.** Fewer lines is the measure only where the shorter version reads at least as well. A dense one-liner replacing a legible branch is a finding not worth making, and so is any merge of two things that change for different reasons.
- **Behaviour is fixed.** Every proposal is behaviour-identical.
- **Documented rules are hard limits.** A repo that documents deep modules, context front doors, or a layer between a job and its business logic pays for that indirection on purpose. Tag such a site `blocked` and name the rule.

Verify every claim before making it. Grep the repo for callers before calling something single-caller, and give the count. Read the callee's contract before calling an error branch unreachable.

Over-generalisation belongs to Standards and comment pruning to Prose.
