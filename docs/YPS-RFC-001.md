# YPS-RFC-001: YLang Protocol Safety (Exploratory)

- **Status:** Exploratory draft — not accepted, not implemented, and not part of the 3.0 release contract.
- **Target branch:** `dev/3.0`
- **Working name:** YPS (YLang Protocol Safety)
- **Related work:** Ownership and Borrowing, Typestate, Session Types, Plaid, Obsidian.

## 1. Summary

YPS explores a compiler-checked way to describe the legal states of a resource and the operations that move it between those states.

The intended distinction is:

- Ownership answers: who owns this resource?
- Borrowing answers: who may access it, and for how long?
- YPS answers: which operations are legal for this resource in its current state, and what state results from an operation?

YPS must compose with YLang ownership and borrowing. It is not a replacement for either system.

This RFC does **not** claim that typestate or protocol checking is a new research concept. Typestate, permission-based state tracking, linear resources, and session types have substantial prior art. YLang's potential contribution would have to be a simpler, coherent integration with its existing language model and compiler.

## 2. Motivation

Ordinary types often describe what operations an object supports in general, but not whether an operation is valid at a particular point in its lifecycle.

Examples include:

- reading a file before it is opened or after it is closed;
- sending on a disconnected or closed connection;
- committing a transaction twice;
- using a resource after it has been consumed.

These errors are often detected only at runtime or by library-specific checks. YPS aims to reject invalid operation sequences during compilation when the state can be established statically.

## 3. Design goals

1. Statically reject invalid resource-state transitions.
2. Integrate with move semantics and the existing ownership model.
3. Permit read-only borrowing without changing the resource state.
4. Make state transitions explicit in function signatures.
5. Keep the surface syntax small and readable.
6. Produce diagnostics that identify the expected and actual states.
7. Define conservative, predictable rules for branches, loops, and error paths.
8. Avoid runtime overhead for state information that is only needed by the compiler.

## 4. Non-goals for the first design

- Replacing or redesigning the borrow checker.
- General-purpose dependent types or arbitrary compile-time computation.
- Runtime state-machine frameworks.
- Automatic verification of arbitrary external systems or network peers.
- Multiparty Session Types in the first milestone.
- Proving that an operating-system resource or remote peer behaves correctly; YPS can verify the program's declared protocol, not the external world.
- Adding a large new object-oriented programming model.

## 5. Illustrative syntax (not final)

The following is a design sketch only. It is not valid YLang syntax today.

```yl
protocol File {
    state Closed;
    state Open;

    transition open: Closed -> Open;
    transition close: Open -> Closed;

    operation read: Open -> Open;
}
```

A resource value carries its protocol state:

```yl
fn string read_file(file: &File<Open>) {
    // Read-only operation. The state remains Open.
}

fn File<Open> open_file(file: File<Closed>) {
    return file.open();
}

fn File<Closed> close_file(file: File<Open>) {
    return file.close();
}
```

The exact constructor and method syntax must be decided only after a parser/type-checker prototype. The important contract is the state transition, not the spelling shown here.

## 6. Core semantic model

### 6.1 State-indexed resource types

A protocol declares a finite set of named states. A resource is typed with one of those states, conceptually `Resource<State>`.

Only operations declared for the current state are callable.

### 6.2 Transitions consume the old state

For the initial safe model, a state-changing operation consumes the old owning value and produces a new value with the destination state:

`Resource<A> -> Resource<B>`

This follows YLang's move semantics and prevents an old owner from remaining usable with a stale state.

### 6.3 Borrowing

A shared borrow may call only operations declared as non-transitioning for the borrowed state. It cannot change the protocol state.

The first prototype should reject state transitions through shared references. Mutable-borrow transitions are deferred until aliasing and state-update rules are proven sound.

### 6.4 Branches

At a control-flow merge, all reachable branches must produce a compatible state for the same resource.

The MVP should require the same state on all branches. State unions or automatic reconciliation are deferred until there is a precise type rule and useful diagnostics.

### 6.5 Loops

A resource's state at the end of a loop body must be compatible with the state required at the loop header. The initial implementation should reject loops whose state changes cannot be proven to return to the required state.

### 6.6 Errors and early returns

Every exit path must account for owned protocol resources. A transition that can fail must describe the state of each result path explicitly. The design must not silently assume that a failed operation leaves the resource unchanged.

### 6.7 Aliasing

YPS must reuse the language's ownership/borrowing guarantees. It must never allow two aliases to claim incompatible mutable states for the same resource.

If the current borrow checker cannot prove a case safe, the initial implementation should reject it rather than add a runtime state check.

## 7. Proposed MVP

The first prototype should support only:

- protocols with a finite set of named states;
- state-indexed resource types;
- explicit owner-consuming transitions;
- read-only borrows that preserve state;
- straight-line code and simple function calls;
- branch merges where every branch ends in the same state;
- diagnostics for invalid operations and invalid transitions.

Defer loops with complex state flow, mutable-borrow transitions, generic protocol composition, async interactions, cross-thread protocols, and multiparty sessions.

## 8. Required compiler architecture work

Before implementation, map the current compiler's type representation, ownership analysis, borrow checking, control-flow representation, and diagnostic pipeline.

The prototype should represent protocol state in the compiler's semantic type information. It must not rely on generated C or LLVM runtime tags to enforce a property that is intended to be statically checked.

A small independent type-checker prototype may be used to validate the rules before modifying the production compiler.

## 9. Acceptance tests

A prototype is not acceptable until it demonstrates:

1. A valid open-read-close sequence compiles.
2. Reading a closed resource is rejected.
3. Closing an already closed resource is rejected.
4. Reusing the pre-transition owner is rejected.
5. A read-only borrow does not consume or change the owner.
6. A state transition cannot occur through a shared borrow.
7. A branch with matching resulting states compiles.
8. A branch with incompatible resulting states is rejected.
9. A loop that violates its state invariant is rejected.
10. Early-return and failure paths account for every owned resource.
11. Existing YLang ownership and borrowing tests remain unchanged and pass.
12. Diagnostics explain the required state, actual state, and transition that produced it.

The prototype must also include negative tests for aliasing and attempted use-after-transition.

## 10. Risks and open questions

- **Complexity:** Combining state tracking and borrowing can become substantially harder than a simple finite-state checker.
- **Control-flow joins:** Different states on different branches require either rejection or a carefully designed state-join operation.
- **Error handling:** Failed transitions must specify whether the resource remains in its old state, moves to a failure state, or is consumed.
- **Generics:** It is not yet clear how protocol states should interact with generic functions and traits.
- **API ergonomics:** Requiring explicit state annotations everywhere could make ordinary code noisy.
- **FFI and external resources:** The compiler can verify declared transitions, not guarantee that an external library or operating system actually followed them.
- **Compatibility:** The feature must not destabilize the existing 2.4 ownership subset or silently change its guarantees.

## 11. Prior art and research

This proposal is informed by, and must be evaluated against:

- Strom and Yemini, *Typestate: A Programming Language Concept for Enhancing Software Reliability* (1986).
- Plaid, a typestate-oriented language with permission-based references.
- Obsidian, combining typestate and linear resources for safer smart contracts.
- Saffrich, Nishida, and Thiemann, *Law and Order for Typestate with Borrowing* (OOPSLA 2024).
- Session Types and multiparty session-type research for communication protocols.

YPS should not claim novelty for these established concepts. Any novelty claim must be based on a clearly demonstrated technical contribution, usability result, or integration that is not already provided by prior systems.

## 12. Decision gate

Do not add YPS to the 3.0 release promise and do not begin production compiler implementation yet.

The next decision requires:

1. A minimal formal model for state transitions, borrowing, branches, loops, and errors.
2. A working standalone type-checker prototype.
3. Positive and negative test suites.
4. A usability comparison against manually encoded typestate in Rust.
5. A review of implementation cost against the existing 3.0 priorities.

If these gates are not met, YPS should remain experimental or be deferred. YBE remains the current signature-capability candidate in the 3.0 roadmap.
