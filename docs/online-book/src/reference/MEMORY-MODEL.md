# YLang Memory Model — RFC

Status on `ylang-2.4-dev`: the C backend implements the `owned_string` move/cleanup subset and a conservative lexical reference/borrow-checking foundation (`&T` and `&mut T`). The reference implementation checks shared/exclusive conflicts, owner mutation and moves while borrowed, lexical scope release, and local reborrowing from `&mut T` into shared or exclusive child references. A parent mutable reference is suspended until its child reborrow ends. It is not a complete borrow checker: returned/escaping references, non-lexical lifetimes, disjoint-field analysis, aggregate/global reference storage, reference rebinding, and full path-sensitive lifetime analysis remain unsupported. Do not describe these facilities as release-stable until the exact release candidate passes the ownership, sanitizer, GCC, Clang, and platform gates. The 2.3.0 compatibility contract remains unchanged.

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

## Proposed ownership categories

The compiler must classify values rather than relying on the C type alone:

1. **Scalar values**: `int`, `float`, `bool`, `char`, and unit-enum values. These are copied by value.
2. **Owned values**: initially dynamic strings, and later owning structs/containers. Every owned value has exactly one owner at a time. Assignment or pass-by-value moves ownership; the old binding becomes unavailable.
3. **Shared immutable borrows**: `&T`. Multiple immutable borrows may coexist while the owner remains alive.
4. **Exclusive mutable borrows**: `&mut T`. Only one exclusive mutable borrow may be active, and no immutable borrow may overlap it.
5. **Non-owning views**: any future slice/string-view type must carry a checked lifetime and may never outlive its backing owner.

The implemented reference syntax is `&T` and `&mut T`; the supported subset and its restrictions are described in the implementation contract below. The categories above remain the intended model, not a claim that every category or lifetime operation is implemented.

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

### Promoted for 2.4: `owned_string`, owning structs, and local fixed arrays

The C backend and semantic checker support:

```yl
let source: owned_string = string.own("YLang");
let joined: owned_string = owned_string.concat(source, "!");
let destination: owned_string = move(joined);
print(source, destination);
```

`owned_string` is a separate C-backend type in the documented YLang 2.4 subset. `string.own(text)` clones text into tracked heap storage; `owned_string.concat/replace/upper/lower` and `io.read_line_owned` / `io.read_file_owned` return owned values. The source of `move(name)` becomes unavailable (diagnostic `E2110`) until reinitialized. Implicit copies of owned bindings are rejected (`E2115`); returning an owned local requires `return move(name)` (`E2116`). Branch, loop, and exhaustive `match` merges account for returning paths, while moves on paths that continue are merged conservatively. Self-move assignment is rejected (`E2114`).

Generated C keeps owned slots initialized to null and emits `yl_release` calls on ordinary scope exit and before `return`, `break`, or `continue`. Transferred values are nulled at the source, so cleanup is safe to run on every path. Assigning a new owned value releases the previous value. The runtime release helper only frees pointers registered by YLang's allocation tracker, so string literals and other untracked pointers are not freed accidentally.

The existing `string` type remains a legacy C-string representation; runtime-created legacy strings can still be retained until process exit. `owned_string`, owning structs with direct/nested `owned_string` fields, and fixed-size local `owned_string` arrays are supported by the C backend only. Global owning storage, dynamic-array struct fields, arrays of owning structs, and owning-struct array parameters remain rejected (`E2118`). Direct `owned_string` fields and nested owning structs are supported with generated recursive move/drop helpers. Field reads are borrowed views; direct `owned_string` field replacement releases the prior owner before installing the new one. Whole owning-struct reassignment and moving fields out are rejected until transactional and partial-move analysis exists. Fixed-size local arrays of `owned_string` are supported when initialized with fresh owned expressions or explicit `move(name)` transfers; element reads are borrowed, while element replacement and move-out are rejected until element-level ownership tracking is implemented. User functions that accept `owned_string` take ownership of that argument; call them with `move(name)` or a fresh owned expression.

`borrowed_string` remains a separate legacy string-view parameter type with its own restrictions; it is not the general reference type. General `&T` / `&mut T` references are implemented separately with conservative lexical tracking. References can be local bindings or direct synchronous function-call arguments, and function parameters may declare reference types. They cannot be returned, stored globally or in aggregates, rebound, or used to borrow temporaries. Field/index borrows lock the whole root binding rather than tracking disjoint places. See `docs/OWNERSHIP-AND-BORROWING.md` for the current implementation contract and explicit unsupported cases.

The runtime also provides an opt-in diagnostic:

```sh
YLANG_MEMORY_STATS=1 ./your-program
```

When the generated program exits normally, it writes a line to standard error with the number of currently tracked payload allocations and their requested payload bytes. The counters saturate rather than wrapping. This is diagnostic instrumentation only: it does not reclaim memory earlier, the byte count excludes tracker-node and allocator overhead, and it is not a measurement of resident RAM. Programs using the existing tracker still retain those allocations until `yl_cleanup()`.

The test suite includes an opt-in fixture and checks that enabling the diagnostic does not alter normal program output. This instrumentation is diagnostic only; it does not implement borrowing or replace the ownership checks above.

## Raw pointers and unsafe operations — partial C-backend subset

The current 2.4 development branch has a deliberately narrow raw-pointer subset. It is **not** a general reference or borrowing system.

- Pointer types are limited to `*int` and `*mut int`; the C backend represents them as `const int64_t *` and `int64_t *`. A mutable pointer may be implicitly converted to an immutable pointer, but an immutable pointer can never be converted to a mutable one.
- `ptr.address_of(name)` and `ptr.address_of_mut(name)` accept only a named `int` variable. The mutable form requires a mutable source binding.
- Raw pointers may be passed as function parameters and returned from functions. The compiler does not prove that a returned or stored pointer outlives its source; validity remains the programmer's responsibility.
- `null` is accepted only with an expected raw-pointer type, and raw pointers may be compared with `null` using `==` and `!=`.
- `ptr.deref(pointer)`, `ptr.write(pointer, value)`, and `ptr.offset(pointer, count)` must appear inside an `unsafe { ... }` block. The compiler diagnoses an offset outside `unsafe` with `E2170`.
- Raw pointers are non-owning. Creating one does not extend the source variable's lifetime, keep its storage alive, or prevent later mutation through another path.
- `unsafe` is an explicit review boundary, not a proof of correctness. The generated runtime traps explicit null dereference, null write, and null pointer offset with a YLang runtime error. The compiler/runtime still do not validate provenance, alignment, dangling pointers, bounds, aliasing, or lifetime. A pointer offset must remain within the same object or exactly one past it; dereferencing a dangling, misaligned, or one-past pointer remains undefined behavior in the generated C program.
- Raw pointers are not accepted by the current FFI v1 boundary.

Prefer fixed arrays, checked buffer APIs, or `owned_string` where possible. Use this subset only when the program author can establish and maintain the pointer's validity manually. General references, borrow checking, and lifetime analysis remain deferred to [issue #138](https://github.com/Yassine-Jemi01/ylang/issues/138); the pointer subset remains partial and tracked in [issue #145](https://github.com/Yassine-Jemi01/ylang/issues/145).

## Remaining borrowing and ownership work

The current reference implementation is a conservative lexical foundation, not a complete lifetime system. Continue in small, reviewable steps:

1. **Control-flow precision**: verify branch joins, loop back-edges, `break`, `continue`, early returns, and unreachable paths so borrow states are neither accidentally released early nor kept alive incorrectly.
2. **Reference ergonomics**: local lexical reborrowing is implemented for `&mut T` to `&T` and nested `&mut T`; safe reference-binding reassignment and non-lexical last-use analysis remain future work.
3. **Place-sensitive analysis**: field/index borrows currently lock the whole root binding; disjoint-field and disjoint-index analysis is not implemented.
4. **Escaping references**: returned references, references in globals/aggregates/containers, and interprocedural lifetime relationships remain rejected until lifetime tracking can prove safety.
5. **Drop glue**: extend the current recursive struct and fixed-array cleanup to tuples and general containers only after partial-initialization and partial-move rules are implemented.
6. **Runtime verification**: test allocation/free behavior under AddressSanitizer and LeakSanitizer where available, including loop-exit and repeated-request stress tests.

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
