# YLang 2.4 — Design Decision Log

**Status:** Experimental design baseline
**Branch:** `feat/2.4-syntax-redesign`
**Compatibility:** YLang 2.3 remains the stable compatibility line. No 2.4 change may silently alter 2.3 behavior.

This document records design decisions proposed for the broader YLang 2.4 development effort. Approval at the design level does not mean a feature is implemented or committed to the 2.4.0 stable release. The authoritative release scope is [ROADMAP-2.4.0.md](ROADMAP-2.4.0.md); proposals not explicitly promoted there are deferred. In particular, FFI v1 ([#144](https://github.com/Yassine-Jemi01/ylang/issues/144)), raw pointers/unsafe ([#145](https://github.com/Yassine-Jemi01/ylang/issues/145)), generics ([#146](https://github.com/Yassine-Jemi01/ylang/issues/146)), dynamic collections ([#147](https://github.com/Yassine-Jemi01/ylang/issues/147)), and general async/concurrency ([#148](https://github.com/Yassine-Jemi01/ylang/issues/148)) remain design work. A feature is complete only after lexer/parser, semantic analysis, code generation/runtime, diagnostics, tests, and documentation support it.

## 1. Surface syntax

```ylang
fn int main() {
    let age: int = 16;
    mut score: float = 98.5;
    const limit: int = 100;
    return 0;
}
```

- Functions use `fn ReturnType name(parameters)`, with no `->` return arrow.
- Parameters use `name: Type`.
- Local declarations require an explicit type; local type inference is not supported.
- `let` declares an immutable binding; its initializer may be evaluated at runtime or compile time.
- `mut` declares a mutable binding; its initializer may be evaluated at runtime or compile time.
- `const` declares an immutable compile-time constant; its value must be evaluable during compilation.

## 2. Memory and safety

- No garbage collector.
- Simplified ownership with move semantics for owning values.
- Primitive scalar types use copy semantics.
- Borrowing is explicit: `&T` for shared immutable borrows and `&mut T` for exclusive mutable borrows.
- Shared borrows may coexist. An exclusive mutable borrow may not overlap with any other borrow of the same value.
- Lifetimes are explicit; lifetime parameter grammar and checking rules must be specified before implementation.
- Raw pointers are supported as a distinct low-level facility. Dereferencing and pointer arithmetic require an `unsafe` context.
- Safe code must prevent data races; unsafe operations do not receive those guarantees automatically.
- Owned values are destroyed deterministically.
- Passing owning values to functions moves by default. Borrowing requires an explicit reference parameter.

## 3. Arrays and aggregate types

- Fixed-size arrays, dynamic arrays, slices, and nested arrays are supported in the design.
- Fixed array lengths are compile-time constants.
- Dynamic arrays own their storage and may grow or shrink.
- Slices are non-owning borrowed views.
- Array indexing performs runtime bounds checks.
- Tuples support mixed types, positional access, nesting, and ownership-aware movement/copying.
- Enums include both simple variants and variants carrying data; `match` provides pattern matching.

Candidate forms (the final grammar and representation must be specified):

```ylang
let samples: int[4] = [10, 20, 30, 40];
mut values: [int] = [10, 20, 30];
let matrix: [[int]] = [[1, 2], [3, 4]];
fn void display(numbers: &[int]) { }
let user: (string, int, bool) = ("Saul", 16, true);
```

## 4. Type system

- Generic functions, structs, and enums are in scope.
- Multiple type parameters and generic constraints are supported.
- Traits and `impl Trait for Type` are supported.
- Operator overloading is trait-based, including indexing through `Index` and `IndexMut`.
- `Result<T, E>` and `Option<T>` are standard result types.
- The `?` operator propagates errors.
- Exact generic, trait, method receiver, pattern, and error-propagation rules must be specified before implementation.

## 5. Concurrency and asynchronous execution

- Async/await is a language feature backed by a lightweight built-in async runtime.
- `Future<T>` is the asynchronous computation abstraction.
- The runtime is architecturally separate from the language core and I/O libraries.
- Multithreading is supported.
- Synchronization primitives include `Mutex<T>`, `RwLock<T>`, `Atomic<T>`, and `Channel<T>`.
- Channels are **bounded only**: each channel has a fixed capacity; sending waits when full and receiving waits when empty; closure is observable by senders and receivers.
- Sending through a channel transfers ownership by default.

## 6. Standard library I/O

- File I/O provides both synchronous and asynchronous APIs.
- The file API covers opening/creating, reading/writing, copying, renaming, deleting, directory operations, metadata, and buffered I/O.
- Networking is in scope: TCP, UDP, DNS, HTTP/HTTPS, and asynchronous networking.
- I/O failures use `Result<T, E>`.

## 7. Implementation constraints

- These decisions are design targets, not implementation claims.
- Preserve the stable 2.3 line; perform breaking work only on the 2.4 development branch.
- Implement features as vertical slices: lexer → parser → AST → semantic analysis → code generation/runtime → positive and negative tests → docs.
- Do not expose a feature as supported merely because its syntax parses.
- Keep backend limitations explicit and diagnose unsupported constructs before code generation.

## 8. Required specification work before the related implementation

1. Specify compile-time constant evaluation rules for `const`, including allowed expressions, dependency ordering, diagnostics, and array-length use.
2. Specify the complete grammar for declarations, types, arrays, references, pointers, lifetimes, generics, traits, async functions, and unsafe blocks.
3. Specify ownership rules for arrays, structs, enums, tuples, closures/callbacks, and channel messages.
4. Specify error behavior for allocation failure, I/O, channel closure, cancellation, and task panics.
5. Specify async runtime scheduling, task cancellation, executor ownership, and the interaction between async tasks and OS threads.
6. Specify TCP/UDP/DNS/HTTP API contracts and platform support.
7. Specify ABI and FFI boundaries, including pointer validity and ownership transfer.

## 9. Definition of done

A feature is complete only when its specification, implementation, diagnostics, tests, generated native code/runtime behavior, and user documentation agree. GCC and Clang coverage and sanitizer tests are required where applicable. Unsupported backends must reject unsupported features with source-located diagnostics.

---

YLang 2.4 is an ambitious capability expansion. The implementation order must prioritize sound foundations over the number of advertised features.