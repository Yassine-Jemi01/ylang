# YLang Ownership and Borrowing — Implementation Contract

Status on `ylang-2.4-dev`: promoted for YLang 2.4 as a bounded conservative lexical reference subset alongside the documented ownership/move checks. The compiler supports local `&T` / `&mut T` bindings, reference parameters, synchronous call-site borrows, reborrowing, and tracked field/index places. This is not a complete borrow checker or full ownership/drop-glue implementation: returned/stored/global/aggregate references, non-lexical lifetimes, disjoint-field analysis, and FFI references remain unsupported. Promotion is limited to the documented C-backend subset and the tested platform matrix.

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
- References may be dereferenced with `*reference`; writes through `*reference` require `&mut T`.
- References are non-owning and do not extend the owner's lifetime. Dereferencing a reference to owned storage yields a borrowed view; it cannot be copied into a new owner, returned as an owner, or passed to an owning parameter. Clone explicitly when a new owner is required.
- Raw pointers remain a separate unsafe facility. Safe references do not inherit raw-pointer unsafety.

## Initial safety boundary

The current foundation uses conservative lexical lifetimes: a local reference keeps its borrow active until the end of the block in which it is declared. Nested blocks release their borrows when leaving the block. It deliberately does not yet implement non-lexical last-use analysis.

The current foundation deliberately rejects cases that require interprocedural or path-sensitive lifetime inference:

- Returning a reference from a function.
- Storing references in globals, structs, tuples, dynamic arrays, or heap-owned containers.
- Borrowing temporaries, function-call results, or values whose place cannot be tracked.
- Borrow expressions are currently supported for local variables, struct/tuple fields, and indexed elements. Shared borrows may read owning array elements, but mutable borrows of owning array elements are rejected until element-level drop glue exists. Field/index borrows conservatively lock the entire root binding; disjoint-field analysis is not implemented yet.
- A reference escaping the lexical scope of its source.
- Reassigning a reference binding while it is live.
- Borrowing through raw pointers or FFI boundaries.
- Creating borrow expressions outside a local reference initializer or a synchronous function-call argument.
- Reassigning a reference binding remains unsupported. Local lexical reborrowing is supported: `&mut T` may produce a child `&T` or `&mut T` binding in a nested scope. The parent mutable reference is unavailable while the child borrow is active and becomes usable again after the child scope ends.

Function parameters may use `&T` and `&mut T`. Callers may pass an existing reference binding or borrow a local place directly (for example, `inspect(&value)` or `update(&mut value)`). Direct call-site borrows last only for the synchronous call. A mutable reference may be viewed as shared for a call expecting `&T`; the caller's exclusive binding remains live after the call. A call may not pass the same owner through overlapping exclusive reference parameters. Extern-C signatures do not accept YLang reference types in the first milestone.

## Borrow checking rules

For each tracked place:

| Existing access | New shared borrow | New mutable borrow | Read | Write/move |
|---|---|---|---|---|
| none | allow | allow | allow | allow |
| shared borrow(s) | allow | reject | allow | reject |
| mutable borrow | reject | reject | reject except through that borrow | reject except through that borrow |

The checker tracks the root owner. It currently treats different fields and indices under that owner as overlapping, which is conservative but safe. A later place-sensitive pass may allow disjoint fields to be borrowed independently.

Borrow lifetimes currently end at the lexical scope of the reference binding; non-lexical last-use analysis is not implemented. Each `match` arm has its own semantic scope even when its body is a single statement, and local borrows are released when that arm exits. Other control-flow joins remain conservative and use the union of potentially-live borrows; this is not full path-sensitive lifetime analysis.

## Ownership and destruction

- Copyable scalar values remain copied by value.
- Owned strings, owning structs, and dynamic arrays remain move-only. A struct containing owned storage may be initialized from fresh field expressions or explicit moves, passed or returned only by transferring the whole value with `move(name)`, and recursively dropped in reverse field order. Field reads are borrowed views; direct `owned_string` field replacement releases the prior value first. Fixed-size local arrays of `owned_string` may own fresh values and explicit `move(name)` transfers; reading an element is a borrow, elements cannot be reassigned or moved out, and array parameters remain unsupported.
- Moving an owner while it is borrowed is rejected.
- Replacing an `owned_string` through `&mut owned_string` releases the previous value before storing the new owner; copying a borrowed view into an owner is rejected.
- Replacing an `Array<int>` through `&mut Array<int>` releases the previous handle before installing the replacement. The replacement must be a fresh array or an explicit `move(name)`; copying another array binding is rejected.
- Mutating or freeing an `Array<int>` while any reference to its owner is live is rejected.
- `array.get` and `array.length` accept `&Array<int>` and `&mut Array<int>` parameters as read-only access to the borrowed handle. `array.push`, `array.set`, `array.resize`, and `array.free` still require the owning `Array<int>` binding.
- Reinitializing a moved binding restores its initialized/owned state.
- Owners are destroyed exactly once on normal scope exit, return, break, and continue.
- Return-value transfer happens before cleanup of the returning function's other locals.
- Cleanup order is reverse declaration order.
- Ownership is supported in direct `owned_string` struct fields and recursively nested structs through generated move/drop helpers. Fixed-size local arrays of `owned_string` use zero-initialized slots and reverse-order cleanup. Whole owning-struct reassignment, moving fields out, arrays of owning structs, tuples containing owners, global owners, dynamic-array fields, and owning-struct array parameters remain rejected until dedicated transactional, partial-move, and element-level drop glue is implemented.
- If a path may leave a value partially initialized, code generation must not run a destructor over uninitialized storage.

## Compiler architecture

1. Intern reference types using (pointee type, mutability), separate from raw pointer types.
2. Parse reference types and borrow/dereference expressions into explicit AST nodes.
3. Track each local's initialization, move state, and borrowed source place in semantic analysis.
4. Add conflict checks for shared/exclusive access, assignment, mutation, and moves.
5. Validate function signatures and call-site borrow contracts; reject borrowed returns in the initial release.
6. Generate portable C pointer representations and ensure references never enter owning cleanup lists.
7. Extend the current recursive struct and fixed-array drop glue to tuples and general containers only after definite-initialization and partial-move analysis exists.

## Required compile-pass tests

- Multiple shared borrows of one immutable or mutable owner.
- One exclusive mutable borrow and writes through it.
- Reborrow a mutable reference as shared or exclusive access in a child lexical scope, then use the parent after the child ends.
- Borrow a struct field and use the borrowed field; disjoint-field simultaneous access remains a future enhancement.
- Borrowed function parameters with nested calls.
- A borrow ends when its binding's lexical block ends.
- A nested block releases its borrow and permits subsequent owner access.
- Safe references may be passed to ordinary YLang functions and dereferenced in the callee.
- Move a fresh owned value into a new owner and release it exactly once.
- Replace owned strings and dynamic-array owners through `&mut`, releasing the old allocation exactly once.
- Reinitialize a moved local and use it again.

## Required compile-fail tests

- Two mutable borrows of the same place.
- Shared plus mutable borrow of the same place.
- Write, move, or reassign the owner while borrowed.
- Mutate or free a dynamic array while a reference to its owner is live.
- Use a reference after its owner leaves scope.
- Return a reference to a local.
- Borrow a temporary.
- Move a borrowed owner.
- Copy a mutable reference.
- Store a reference in an aggregate or global in the initial milestone.
- Use a reference after its own binding is moved or leaves scope.

## Acceptance gates

A milestone is not complete until its compile-pass and compile-fail fixtures run under GCC and Clang, the Nix package test succeeds, and ASan/UBSan pass. Tests must cover branch joins, loops, early returns, break/continue, nested scopes, reinitialization, and imported function signatures. The compiler must produce a specific diagnostic for each rejected case rather than crash or emit invalid C.
