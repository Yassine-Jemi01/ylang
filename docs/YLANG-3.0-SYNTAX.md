# YLang 3.0 — Syntax and Migration Baseline

**Status:** Development design baseline; not a stable language specification.  
**Development version:** `3.0.0-dev`  
**Compatibility:** YLang 2.3.x remains the stable compatibility line.

YLang 3.0 is the home for the breaking syntax redesign. The compiler must not silently reinterpret existing 2.x source. A 3.0 feature is supported only after its lexer, parser, AST, semantic analysis, C backend/runtime, diagnostics, positive and negative tests, and documentation agree.

## 1. Declarations

The selected declaration direction puts the binding name before its type and makes mutability explicit:

```ylang
let age: int = 16;
mut score: float = 98.5;
const limit: int = 100;
```

- `let name: Type` declares an immutable binding.
- `mut name: Type` declares a mutable binding.
- `const name: Type` declares an immutable compile-time constant; it must be initialized by a compile-time-evaluable expression.
- Local declarations require explicit type annotations; implicit local type inference is not part of this baseline.

## 2. Functions

Functions use the return type before the function name. The old `-> Type` form is not used in the new syntax:

```ylang
fn int add(left: int, right: int) {
    return left + right;
}

fn void greet(name: string) {
    print("Hello", name);
}

fn int main() {
    let answer: int = add(20, 22);
    print(answer);
    return 0;
}
```

- Function form: `fn ReturnType name(parameters) { ... }`.
- Parameter form: `name: Type`.
- Functions returning no value use explicit `void`.

## 3. Types and collections — design targets

The following forms are design targets, not claims of compiler support:

```ylang
let samples: int[4] = [10, 20, 30, 40];
mut values: [int] = [10, 20, 30];
let matrix: [[int]] = [[1, 2], [3, 4]];
fn void display(numbers: &[int]) {
    // read-only borrowed slice
}
let user: (string, int, bool) = ("YLang", 16, true);
```

Fixed arrays, dynamic arrays, slices, nested arrays, and tuples require specified allocation, ownership, copy/move, bounds, and destruction behavior before they can be advertised as implemented.

## 4. Memory and safety direction

- No garbage collector.
- Primitive scalar values use copy semantics.
- Owning values move by default; explicit copying must be defined by type/API.
- `&T` is a shared immutable borrow; `&mut T` is an exclusive mutable borrow.
- Raw pointer dereference and pointer arithmetic require an `unsafe` context.
- Lifetimes, aliasing, nullability, pointer provenance, FFI, and deterministic destruction need explicit rules and tests.

This direction does not imply Rust-equivalent safety. No memory-safety guarantee should be claimed until the implementation and its limits are independently validated.

## 5. Migration examples

| YLang 2.x | YLang 3.0 direction |
| --- | --- |
| `let int age = 16;` | `let age: int = 16;` |
| `let int score = 0;` (mutable) | `mut score: int = 0;` |
| `let const int LIMIT = 10;` | `const LIMIT: int = 10;` |
| `function add(int a, int b) -> int` | `fn int add(a: int, b: int)` |
| `function main() -> int` | `fn int main()` |

## 6. Implementation order and acceptance

1. Freeze the grammar and compile-time constant rules.
2. Add lexer tokens and focused lexer tests.
3. Implement declarations and function signatures as one vertical slice through AST, parser, semantic analysis, C code generation, and diagnostics.
4. Add negative tests for mutability, missing annotations, invalid constants, and malformed signatures.
5. Implement ownership and borrowing before exposing slices, owning collections, or raw pointers.
6. Add aggregate types, generics/traits, `Option`/`Result`, and async/concurrency only after their semantics and runtime contracts are specified.
7. Keep the 2.3.x compatibility suite green throughout.

Until a feature passes this acceptance path, treat its syntax and examples as design material only.
