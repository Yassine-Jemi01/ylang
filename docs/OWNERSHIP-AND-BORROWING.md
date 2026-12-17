# YLang Ownership and Borrowing — Implementation Contract

Status: implementation plan for the 2.5 development line. This document does not claim that general references or a borrow checker are implemented.

## Goals

YLang keeps deterministic ownership and a C-like cost model. Owned resources have one owner, move transfers that ownership, and borrowing creates temporary non-owning access. No tracing garbage collector, implicit reference counting, or hidden heap allocation is introduced.

## Surface model

The intended syntax is:

```yl
let mut count: int = 10;
let read: &int = &count;
let mut write: &mut int = &mut count;

fn int inspect(value: &int) {
    return *value;
}

fn void update(value: &mut int) {
    *value = *value + 1;
}
```

- `T` is an ordinary value.
- `move(value)` transfers an owned value and invalidates the source binding.
- `&T` is a shared immutable borrow. Any number of shared borrows may coexist.
- `&mut T` is an exclusive mutable borrow. It may not overlap any other borrow of the same place.
- A mutable borrow may be reborrowed immutably for a shorter nested lifetime; an immutable borrow may never be upgraded to mutable.
- References are non-owning and do not extend the owner's lifetime.
- Raw pointers remain a separate unsafe facility. Safe references do not inherit raw-pointer unsafety.

## Initial safety boundary

The first implementation will deliberately reject cases that require interprocedural or path-sensitive lifetime inference:

- Returning a reference from a function.
- Storing references in globals, structs, tuples, dynamic arrays, or heap-owned containers.
- Borrowing temporaries, function-call results, or values whose place cannot be tracked.
- A reference escaping the lexical scope of its source.
- Reassigning a reference binding while it is live.
- Borrowing through raw pointers or FFI boundaries.

Function parameters may use `&T` and `&mut T`. The call-site borrow must remain valid for the entire synchronous call. Extern-C signatures do not accept YLang reference types in the first milestone.

## Borrow checking rules

For each tracked place:

| Existing access | New shared borrow | New mutable borrow | Read | Write/move |
|---|---|---|---|---|
| none | allow | allow | allow | allow |
| shared borrow(s) | allow | reject | allow | reject |
| mutable borrow | reject | reject | reject except through that borrow | reject except through that borrow |

The checker must track the source place, not merely its base type. Distinct struct fields may be borrowed independently when the compiler can prove they do not overlap. Dynamic indices are conservatively treated as potentially aliasing.

Borrow lifetimes initially end at the last use where reliable last-use analysis is available; otherwise they end at the lexical scope of the reference binding. The implementation must never shorten a lifetime based on an unsafe guess. Control-flow joins use the union of potentially-live borrows.

## Ownership and destruction

- Copyable scalar values remain copied by value.
- Owned strings and dynamic arrays remain move-only.
- Moving an owner while it is borrowed is rejected.
- Reinitializing a moved binding restores its initialized/owned state.
- Owners are destroyed exactly once on normal scope exit, return, break, and continue.
- Return-value transfer happens before cleanup of the returning function's other locals.
- Cleanup order is reverse declaration order.
- Aggregate ownership (struct fields, tuples, arrays of owners) is enabled only after recursive drop glue and partial-initialization rules are implemented and tested.
- If a path may leave a value partially initialized, code generation must not run a destructor over uninitialized storage.

## Compiler architecture

1. Intern reference types using (pointee type, mutability), separate from raw pointer types.
2. Parse reference types and borrow/dereference expressions into explicit AST nodes.
3. Track each local's initialization, move state, and borrowed source place in semantic analysis.
4. Add conflict checks for shared/exclusive access, assignment, mutation, and moves.
5. Validate function signatures and call-site borrow contracts; reject borrowed returns in the initial release.
6. Generate portable C pointer representations and ensure references never enter owning cleanup lists.
7. Expand drop glue to aggregates only after definite-initialization and partial-move analysis exists.

## Required compile-pass tests

- Multiple shared borrows of one immutable or mutable owner.
- One exclusive mutable borrow and writes through it.
- Reborrow a mutable reference as a shared reference for a nested call.
- Borrow a struct field and independently access a disjoint field.
- Borrowed function parameters with nested calls.
- A borrow ends when its binding's lifetime ends.
- Move a fresh owned value into a new owner and release it exactly once.
- Reinitialize a moved local and use it again.

## Required compile-fail tests

- Two mutable borrows of the same place.
- Shared plus mutable borrow of the same place.
- Write, move, or reassign the owner while borrowed.
- Use a reference after its owner leaves scope.
- Return a reference to a local.
- Borrow a temporary.
- Move a borrowed owner.
- Copy a mutable reference.
- Store a reference in an aggregate or global in the initial milestone.
- Use a reference after its own binding is moved or leaves scope.

## Acceptance gates

A milestone is not complete until its compile-pass and compile-fail fixtures run under GCC and Clang, the Nix package test succeeds, and ASan/UBSan pass. Tests must cover branch joins, loops, early returns, break/continue, nested scopes, reinitialization, and imported function signatures. The compiler must produce a specific diagnostic for each rejected case rather than crash or emit invalid C.
