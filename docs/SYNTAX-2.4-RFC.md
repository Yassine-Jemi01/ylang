# YLang 2.4 Syntax Redesign — RFC

**Status:** Draft — design decisions recorded, grammar not yet frozen
**Target:** broader syntax design; not a complete 2.4.0 release commitment
**Branch:** `feat/2.4-syntax-redesign`
**Stable line:** YLang 2.3 remains unchanged

This RFC records possible syntax direction, not a list of features promised in YLang 2.4.0. The actual release subset is defined by [ROADMAP-2.4.0.md](ROADMAP-2.4.0.md). The broader pointer/reference/lifetime model ([#145](https://github.com/Yassine-Jemi01/ylang/issues/145)), generics ([#146](https://github.com/Yassine-Jemi01/ylang/issues/146)), dynamic collections ([#147](https://github.com/Yassine-Jemi01/ylang/issues/147)), and general async/concurrency ([#148](https://github.com/Yassine-Jemi01/ylang/issues/148)) remain deferred design work. The release branch contains only the restricted `*int`/`*mut int` unsafe-only C-backend pointer subset. The approved design notes are recorded in [YLANG-2.4-DECISIONS.md](YLANG-2.4-DECISIONS.md). Neither document claims that the broader deferred designs are implemented.

## 1. Goals

- Make declarations consistent and readable.
- Put variable names before their types.
- Use one function declaration form.
- Make mutability explicit.
- Make ownership, borrowing, and unsafe operations explicit.
- Keep the parser, type checker, native backend, diagnostics, and tests aligned.

## 2. Declarations

Approved direction:

```ylang
let age: int = 16;
mut score: float = 98.5;
const limit: int = 100;

fn int main() {
    return 0;
}

fn int add(a: int, b: int) {
    return a + b;
}

fn void greet(name: string) {
    print("Hello", name);
}
```

Rules:

- Local declarations require an explicit type annotation; no local type inference.
- `let` declares an immutable binding; its initializer may be evaluated at runtime or compile time.
- `mut` declares a mutable binding; its initializer may be evaluated at runtime or compile time.
- `const` declares an immutable compile-time constant; its value must be evaluable during compilation.
- Functions use `fn ReturnType name(...)`; the `-> Type` return syntax is not selected.
- Parameters use `name: Type`.
- `void` is explicit for functions with no return value.

## 3. Types and aggregates

Design-approved capabilities include fixed-size arrays, dynamic arrays, slices, nested arrays, tuples, enums with data-carrying variants, and `match`. Candidate examples:

```ylang
let samples: int[4] = [10, 20, 30, 40];
mut values: [int] = [10, 20, 30];
let matrix: [[int]] = [[1, 2], [3, 4]];
fn void display(numbers: &[int]) { }
let user: (string, int, bool) = ("Saul", 16, true);
```

Required before implementation: final grammar, allocation and failure behavior, ownership of elements, resizing rules, slice lifetimes, nested-array representation, and destruction behavior.

## 4. Memory model

The selected direction is no garbage collector, simplified ownership, move-by-default for owning values, automatic copy for primitive scalar types, explicit shared (`&T`) and exclusive (`&mut T`) borrows, explicit lifetimes, deterministic destruction, and raw pointers whose dereference and pointer arithmetic require `unsafe`.

The exact grammar and semantic rules for lifetimes, raw pointers, nullability, provenance, aliasing, and FFI boundaries must be specified before implementation. Safe code must reject conflicting borrows and data races.

## 5. Type-system features

Generics for functions/structs/enums, generic constraints, traits, `impl`, trait-based operator overloading, `Index`/`IndexMut`, `Result<T, E>`, `Option<T>`, and `?` are in scope. Their grammar, type-checking rules, monomorphization strategy, method receivers, and diagnostics remain to be specified.

## 6. Async, concurrency, and standard library

- Async/await with a lightweight runtime and `Future<T>` abstraction.
- Runtime architecture remains separate from the language core and I/O libraries.
- Multithreading and synchronization primitives: `Mutex<T>`, `RwLock<T>`, `Atomic<T>`, and `Channel<T>`.
- Channels are bounded only; sending waits when full, receiving waits when empty, and closure is observable.
- File I/O has synchronous and asynchronous APIs.
- Networking includes TCP, UDP, DNS, HTTP/HTTPS, and async networking.
- I/O operations report failures through `Result<T, E>`.

Runtime scheduling, cancellation, task failure, channel closure semantics, platform APIs, and network API contracts must be specified before those features are implemented.

## 7. Compatibility and rollout

- YLang 2.3 remains the stable compatibility line.
- All breaking syntax work happens on the experimental 2.4 branch.
- Do not silently reinterpret 2.3 syntax.
- Provide migration documentation before a stable 2.4 release.

## 8. Implementation sequence

1. Freeze the grammar and specify compile-time constant evaluation for `const` (allowed expressions, dependency ordering, diagnostics, and array-length use).
2. Add lexer tokens and focused lexer tests.
3. Implement declarations and function syntax as a vertical slice through parser, AST, semantic analysis, and C code generation.
4. Implement the memory model before exposing references, pointers, slices, or owning collections.
5. Add aggregate types and generic programming after the type representation is ready.
6. Implement async/concurrency and standard-library I/O against documented runtime contracts.
7. Require positive and negative tests, runtime tests, diagnostics, backend checks, and documentation for every feature.

## 9. Acceptance criteria

A feature is supported only when its grammar, type rules, diagnostics, generated native code/runtime behavior, and tests agree. Syntax acceptance alone is not implementation. Unsupported backends must reject unsupported constructs before emission with source-located diagnostics.

---

See [YLANG-2.4-DECISIONS.md](YLANG-2.4-DECISIONS.md) for the approved design decision log.