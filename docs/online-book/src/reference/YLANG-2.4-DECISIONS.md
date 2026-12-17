# YLang 2.4 — Design Decision Log

**Status:** Experimental design baseline
**Branch:** `feat/2.4-syntax-redesign`
**Compatibility:** YLang 2.3 remains the stable compatibility line. No 2.4 change may silently alter 2.3 behavior.

This document records design decisions proposed for the broader YLang 2.4 development effort. Approval at the design level does not mean a feature is implemented or committed to the 2.4.0 stable release. The authoritative release scope is [ROADMAP-2.4.0.md](ROADMAP-2.4.0.md); proposals not explicitly promoted there are deferred. The current 2.4.0 branch contains a typed C-backend raw-pointer subset for scalar/fixed-width, enum, non-owning struct/tuple, string-view, handle, and nested-pointer targets; the broader pointer-safety/reference/lifetime design tracked by [#145](https://github.com/Yassine-Jemi01/ylang/issues/145) remains deferred. FFI v1 ([#144](https://github.com/Yassine-Jemi01/ylang/issues/144)), general borrowing/lifetimes ([#138](https://github.com/Yassine-Jemi01/ylang/issues/138)), generics ([#146](https://github.com/Yassine-Jemi01/ylang/issues/146)), dynamic collections ([#147](https://github.com/Yassine-Jemi01/ylang/issues/147)), and general async/concurrency ([#148](https://github.com/Yassine-Jemi01/ylang/issues/148)) remain partial or deferred as stated in the roadmap. A feature is complete only after lexer/parser, semantic analysis, code generation/runtime, diagnostics, tests, and documentation support it.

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
- The long-term design allows raw pointers as a distinct low-level facility; dereferencing and pointer arithmetic require an `unsafe` context.
- The current 2.4.0 implementation supports typed `*T`/`*mut T` on the C backend for the documented scalar/fixed-width, enum, non-owning struct/tuple, string-view, handle, and nested-pointer subset. It has no automatic lifetime, provenance, alignment, bounds, or aliasing analysis; dereference/write/offset are explicitly unsafe and null operations trap. See [POINTERS-AND-COMPOSITION.md](POINTERS-AND-COMPOSITION.md).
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

## 10. Evidence-based 2.4 release choices

These rules apply to the 2.4.0 release subset. They are deliberately narrower than the long-term design targets above.

1. **Readable, explicit declarations.** Keep the approved name-first typed forms (`let value: Type`, `mut value: Type`, `fn ReturnType name(...)`). Do not add local type inference, hidden numeric promotions, implicit ownership conversions, or syntax aliases without a concrete readability or interoperability benefit.
2. **Checked numeric boundaries.** Fixed-width arithmetic and explicit narrowing/conversion must preserve the destination range. Out-of-range conversion traps; it must never silently wrap or truncate. This follows the general lesson that representation changes should be explicit at the call site and checked at the boundary.
3. **Pay for features only when used.** Prefer direct C representations and small runtime helpers over a mandatory runtime or invisible per-value metadata. This is a design target, not a blanket zero-cost claim: benchmark any abstraction with material runtime or code-size cost. Bjarne Stroustrup describes C++'s goals as direct hardware mapping, controlling complexity, and zero-overhead abstractions; YLang adopts the constraint as a goal, not the entirety of C++'s object model. See [Stroustrup's CCF interview](https://stroustrup.com/China-interview.pdf).
4. **Deterministic ownership, without pretending to have a full borrow checker.** Keep `owned_string` move/cleanup semantics explicit and test normal and early-exit cleanup. This takes direction from C++ RAII's scoped resource management, but YLang 2.4 does not promise general destructors, arbitrary move-only types, or Rust-like lifetime safety. See the [C++ Core Guidelines on RAII](https://isocpp.github.io/CppCoreGuidelines/CppCoreGuidelines#Rr-raii).
5. **Unsafe is a visible audit boundary.** The current typed raw-pointer subset is available on the C backend for scalar/fixed-width, enum, non-owning struct/tuple, string-view, handle, and nested-pointer targets. Dereference, write, and offset require `unsafe`; the programmer must uphold pointer validity, provenance, alignment, bounds, aliasing, and lifetime. An `unsafe` block is not a proof of safety. This matches the key boundary in Rust's raw-pointer model: raw pointers do not provide liveness/safety guarantees, and dereference is unsafe. YLang deliberately does not claim Rust's reference/borrow-checker guarantees. See the [Rust Reference: pointer types](https://doc.rust-lang.org/reference/types/pointer.html).
6. **FFI remains a thin C ABI import boundary.** The C and Rust fixtures demonstrate that the supported scalar ABI path interoperates with both languages. They do not establish support for C exports, aggregates, callbacks, variadics, generated headers, or project-level linker metadata. Add each only with a written ABI contract and cross-language fixtures.
7. **Defer generic machinery until the compiler can explain it well.** Generics, traits, `Option`, and `Result` stay deferred rather than being introduced as partially checked syntax. A future design must define constraints, type checking, instantiation/code generation, diagnostics, recursion/monomorphization limits, and standard-library use cases first. Go's design discussion explicitly weighs generic capability against type-system/runtime complexity and emphasizes minimizing concepts while preserving clarity; YLang uses that as a decision test, not as a claim that Go's choice must be copied. See the [Go FAQ](https://go.dev/doc/faq#beginning_generics) and [Why Generics?](https://go.dev/blog/why-generics).
8. **No fake general async model.** HTTP tasks/streams remain focused library facilities. Do not describe them as general async/await, a Future executor, threads, channels, or general socket concurrency; those require their own scheduler, cancellation, ownership, and error contracts.

The release roadmap is the final authority whenever this decision log and an implementation snapshot appear to disagree.

---

YLang 2.4 is an ambitious capability expansion. The implementation order must prioritize sound foundations over the number of advertised features.