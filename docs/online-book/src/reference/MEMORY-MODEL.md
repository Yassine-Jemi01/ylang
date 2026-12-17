# YLang Memory Model — RFC

Status: YLang 2.4 promotes the documented `owned_string` move/cleanup subset and a bounded conservative local lexical `&T` / `&mut T` reference subset for the C backend. This is not a complete borrow checker or full ownership/drop-glue implementation. Returned/stored/global/aggregate references, non-lexical lifetimes, disjoint-field analysis, and FFI references remain unsupported and are tracked in [issue #138](https://github.com/Yassine-Jemi01/ylang/issues/138). These facilities are outside the stable 2.3 compatibility contract.

## Goals

- Keep the default language free of a tracing garbage collector and of periodic GC pauses.
- Free owned heap allocations deterministically when their owner leaves its lifetime.
- Reject use-after-move, dangling borrows, and conflicting mutable borrows at compile time.
- Preserve checked integer arithmetic and array bounds checks unless the compiler proves a check unnecessary.
- Avoid reference counting on ordinary owned values; no cycle collector should be required for the core model.
- Preserve the stable 2.3.0 language contract; new ownership and borrowing behavior is scoped to the documented 2.4 subset or later work.

## Non-goals for the first milestone

- A tracing garbage collector.
- Shared mutable ownership, weak references, or cyclic owning references.
- A global allocator replacement or a promise that every program will be faster than C.
- Silently changing existing `string`, array, or struct behavior before a migration plan exists.
- Treating C code generation as a memory-safety sandbox.

## Ownership categories and design background

The compiler must classify values rather than relying on the C type alone:

1. **Scalar values**: `int`, `float`, `bool`, `char`, and unit-enum values. These are copied by value.
2. **Owned values**: initially dynamic strings, and later owning structs/containers. Every owned value has exactly one owner at a time. Assignment or pass-by-value moves ownership; the old binding becomes unavailable.
3. **Shared immutable borrows**: `&T`. Multiple immutable borrows may coexist while the owner remains alive.
4. **Exclusive mutable borrows**: `&mut T`. Only one exclusive mutable borrow may be active, and no immutable borrow may overlap it.
5. **Non-owning views**: any future slice/string-view type must carry a checked lifetime and may never outlive its backing owner.

The notation above describes the ownership categories. The current compilable reference syntax and its strict limitations are documented in the promoted 2.4 subset below; broader lifetime inference remains deferred.

## Lifetime and cleanup rules

- A local owner is destroyed at the end of its lexical scope.
- Returning an owned value transfers ownership to the caller.
- Returning a borrow is allowed only when the type system can prove that the referent outlives the returned borrow; the first implementation may forbid borrowed returns.
- Passing an owned value to an ordinary by-value parameter transfers ownership. A borrow parameter does not consume its argument.
- Every control-flow exit (`return`, `break`, `continue`, and normal block exit) must run exactly the destructors for owners whose scopes are exited.
- Cleanup must be emitted on all paths. The generated C must not rely on non-portable compiler extensions for destructors.
- A resource is released exactly once. Use-after-move and double-release must be rejected or made impossible by generated code.
- If ownership cannot be determined, compilation must fail with an actionable diagnostic rather than guessing.

## YLang 2.4 ownership subset and remaining borrowing work

### Promoted for 2.4: `owned_string` and explicit moves

The C backend and semantic checker support:

```yl
let owned_string source = string.own("YLang");
let owned_string joined = owned_string.concat(source, "!");
let owned_string destination = move(joined);
print(source, destination);
```

`owned_string` is a separate C-backend type in the documented YLang 2.4 subset. `string.own(text)` clones text into tracked heap storage; `owned_string.concat/replace/upper/lower` and `io.read_line_owned` / `io.read_file_owned` return owned values. The source of `move(name)` becomes unavailable (diagnostic `E2110`) until reinitialized. Implicit copies of owned bindings are rejected (`E2115`); returning an owned local requires `return move(name)` (`E2116`). Moves are merged conservatively across branches, loops, and exhaustive `match` arms. Self-move assignment is rejected (`E2114`).

Generated C keeps owned slots initialized to null and emits `yl_release` calls on ordinary scope exit and before `return`, `break`, or `continue`. Transferred values are nulled at the source, so cleanup is safe to run on every path. Assigning a new owned value releases the previous value. The runtime release helper only frees pointers registered by YLang's allocation tracker, so string literals and other untracked pointers are not freed accidentally.

The existing `string` type remains a legacy C-string representation; runtime-created legacy strings can still be retained until process exit. `owned_string` is supported only by the C backend for now. Global owned strings remain unsupported. Direct and nested owning struct fields, plus fixed-size local arrays of `owned_string`, are supported in the documented subset; array elements cannot be reassigned or moved out, and owning array parameters remain unsupported. General dynamic containers and aggregate drop glue beyond the documented cases are deferred. User functions that accept `owned_string` take ownership of that argument; call them with `move(name)` or a fresh owned expression.

The separate, unpromoted `borrowed_string` view remains a legacy parameter-only string view, distinct from the promoted `&T` / `&mut T` reference syntax below. Such parameters are immutable, are passed as non-owning pointers, and cannot be stored in a local/global variable, a struct field, or a return type. They may be forwarded only to other `borrowed_string` parameters or used immediately by non-retaining string helpers. An `owned_string` temporary is rejected when passed into a borrowed parameter because the temporary would have no named owner to keep it alive for the call. The promoted reference subset is still lexical and conservative; it does not provide returned borrows, non-lexical lifetime inference, or general alias analysis.

The runtime also provides an opt-in diagnostic:

```sh
YLANG_MEMORY_STATS=1 ./your-program
```

When the generated program exits normally, it writes a line to standard error with the number of currently tracked payload allocations and their requested payload bytes. The counters saturate rather than wrapping. This is diagnostic instrumentation only: it does not reclaim memory earlier, the byte count excludes tracker-node and allocator overhead, and it is not a measurement of resident RAM. Programs using the existing tracker still retain those allocations until `yl_cleanup()`.

The test suite includes an opt-in fixture and checks that enabling the diagnostic does not alter normal program output. This instrumentation is diagnostic only; it does not implement borrowing or replace the ownership checks above.

### Promoted for 2.4: conservative lexical references

The C backend supports local `&T` shared and `&mut T` exclusive references under conservative lexical lifetimes.

- References may be declared as local bindings, used as function parameters, and passed through synchronous call-site borrows.
- A mutable reference can be reborrowed as shared or mutable in a nested lexical scope. The parent reference is unavailable while its child reborrow is active.
- Local struct/tuple fields and indexed elements can be borrowed. Shared borrows may read owning array elements, but mutable borrows of owning array elements are rejected until element-level drop glue exists. The checker conservatively tracks the root binding, so distinct fields or indices are treated as overlapping.
- Shared borrows may coexist. A mutable borrow excludes other access to the same tracked place. Moving or mutating an owner while borrowed is rejected.
- Branch, match-arm, loop-body, `for`-initializer, `break`, `continue`, and early-return scope exits are covered by regression tests.
- References cannot be returned, stored in globals or aggregate fields, placed in dynamic arrays, or passed across FFI boundaries. Reference binding reassignment and non-lexical last-use analysis are not supported.
- A local reference does not extend its owner's lifetime. The compiler does not claim a Rust-equivalent borrow checker or general lifetime safety.

See [the ownership and borrowing implementation contract](OWNERSHIP-AND-BORROWING.md) for the exact accepted and rejected cases.
## Raw pointers and unsafe operations — partial C-backend subset

The current 2.4 development branch has a deliberately narrow raw-pointer subset. It is **not** a general reference or borrowing system.

- Pointer types are limited to `*int` and `*mut int`; the C backend represents them as `const int64_t *` and `int64_t *`.
- `ptr.address_of(name)` and `ptr.address_of_mut(name)` accept only a named `int` variable. The mutable form requires a mutable source binding.
- `ptr.deref(pointer)`, `ptr.write(pointer, value)`, and `ptr.offset(pointer, count)` must appear inside an `unsafe { ... }` block. The compiler diagnoses an offset outside `unsafe` with `E2170`.
- Raw pointers are non-owning. Creating one does not extend the source variable's lifetime, keep its storage alive, or prevent later mutation through another path.
- `unsafe` is an explicit review boundary, not a proof of correctness. The compiler does not check nullness, provenance, alignment, dangling pointers, bounds, aliasing, or lifetime. A pointer offset must remain within the same object or exactly one past it; dereferencing a null, dangling, misaligned, or one-past pointer is undefined behavior in the generated C program.
- Raw pointers are not accepted by the current FFI v1 boundary.

Prefer fixed arrays, checked buffer APIs, or `owned_string` where possible. Use this subset only when the program author can establish and maintain the pointer's validity manually. General lifetime analysis and generalized reference semantics remain deferred to [issue #138](https://github.com/Yassine-Jemi01/ylang/issues/138); the raw-pointer subset remains partial and tracked in [issue #145](https://github.com/Yassine-Jemi01/ylang/issues/145).

## Deferred borrowing and ownership expansion

Implement this in small, reviewable steps:

1. **Flow-sensitive ownership facts (in progress)**: current checks model explicit moves and merge them conservatively, but complex control-flow should continue to gain regression cases.
2. **Non-lexical lifetime analysis**: extend the conservative lexical checker with proven last-use and path-sensitive lifetime analysis. Keep returned references and escaping storage rejected until a complete lifetime contract exists.
3. **Signature and inter-module ownership contracts**: make ownership transfer vs borrow behavior explicit for all functions and imported signatures.
4. **Cleanup coverage**: expand and verify cleanup for all control-flow edges, then add arrays, structs, globals, and nested owners only when their drop semantics are defined.
5. **Runtime verification**: test allocations/frees under AddressSanitizer and LeakSanitizer where available, plus repeated-request stress tests.
6. **Expand only after parity**: add arrays and structs with owned fields once strings pass the full test matrix.

## Required compile-pass tests

- Moving an owned value makes its source binding unavailable.
- An immutable borrow can be read multiple times while its owner is alive.
- Mutation through `&mut T` is permitted only with exclusive access.
- Returning an owned value keeps it valid in the caller.
- Inner-scope cleanup does not invalidate values that were moved out.
- All valid examples have identical observable behavior under GCC and Clang.

## Required compile-fail tests

- Use after move.
- Borrow after owner destruction / returning a local borrow.
- Two overlapping mutable borrows.
- Mutable and immutable borrows that overlap incompatibly.
- Double move from one binding.
- Moving a value while it is borrowed.
- Invalid use of a moved value on any control-flow branch.

## Performance and memory acceptance criteria

- No regression in stable 2.3.0 behavior; the ownership additions remain outside its compatibility contract.
- For a long-running test that repeatedly creates and discards owned buffers, live owned bytes must return to a bounded baseline after each request/scope completes.
- Measure peak RSS, total allocated bytes, total freed bytes, and request throughput; RSS alone is insufficient because allocators may retain freed pages.
- Compare equivalent workloads with equivalent overflow/bounds semantics and the same native compiler flags.
- No performance claim based on one microbenchmark. Use repeated runs, warmups, multiple workload families, and report medians and variance.
- Keep checked arithmetic and bounds checks unless proven redundant by analysis. Any check-elision optimization needs tests that cover both provably safe and potentially overflowing inputs.

## Open design decisions

- Whether current `string` remains a copyable borrowed view and a new `String` type owns bytes, or whether a future major release changes `string` to an owned, move-only value.
- Borrow syntax and inference rules.
- Whether array slices are introduced with the first owned type or later.
- How imported functions expose ownership/borrow information in module signatures.
- How debug diagnostics explain ownership conflicts without producing cascaded errors.
