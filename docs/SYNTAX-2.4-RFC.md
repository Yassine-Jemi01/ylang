# YLang 2.4 Syntax Redesign — RFC

**Status:** Draft  
**Target:** YLang 2.4 experimental development  
**Base:** `ylang-2.4-dev`  
**Scope:** Surface syntax and the language rules required to implement it safely.

This RFC records the proposed direction for the 2.4 syntax redesign. It does not claim that the syntax is implemented or that the open semantic questions are settled. The stable YLang 2.3 language must remain unchanged.

## 1. Goals

- Make declarations consistent and readable.
- Put variable names before their types.
- Use one clear function declaration form.
- Distinguish mutable bindings from immutable constants.
- Provide a coherent syntax for fixed arrays, dynamic arrays, nested arrays, slices, references, and raw pointers.
- Keep high-level code approachable while making low-level operations explicit.
- Avoid syntax that cannot be supported consistently by the parser, type checker, C backend, and tests.

## 2. Proposed declaration syntax

### Variables

```ylang
let age: int = 16;
let score: float = 98.5;
let username: string = "YLang";

const max_users: int = 100;
const app_name: string = "YLang";
```

Proposed meaning:

- `let` declares a mutable local binding.
- `const` declares an immutable binding.
- A declared type follows the name after `:`.
- Type inference may be considered when an initializer is present, but explicit types remain supported and should be encouraged in public APIs.

Approved semantics for YLang 2.4: `const` creates an immutable binding. Its initializer may be evaluated at runtime; compile-time evaluation is not required. Reassignment is rejected by semantic analysis.

### Functions

Approved direction for the 2.4 redesign:

```ylang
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

- `fn` begins a function declaration.
- The return type immediately follows `fn`.
- The function name follows the return type.
- Parameters use `name: Type`.
- The return type is explicit, including `void` for functions that return no value.
- The `-> Type` form is not the selected 2.4 syntax.

This replaces the existing `function name(...)` form in the redesigned syntax. It is a breaking syntax change and must not silently alter 2.3 source compatibility.

## 3. Array type direction

YLang already has fixed-size array support. The redesign must distinguish fixed-size arrays from dynamically sized arrays and non-owning slices.

Proposed notation for discussion:

```ylang
let samples: int[4] = [10, 20, 30, 40]; // fixed-size array
let values: [int] = [10, 20, 30];       // dynamic array
let matrix: [[int]] = [[1, 2], [3, 4]]; // nested dynamic arrays
```

A slice should be a non-owning view, not another spelling for an owned dynamic array. Candidate notation is `&[int]`, subject to the ownership and lifetime RFC.

Required semantics before implementation:

- Who owns the storage?
- Can the array grow or shrink?
- What happens when it is passed to a function?
- Are elements copied, moved, or borrowed?
- Are nested arrays independently resizable?
- How are bounds checks and allocation failures reported?
- Can arrays contain owned values, and how are those values destroyed?

## 4. References and pointers

The memory model RFC proposes shared immutable borrows (`&T`) and exclusive mutable borrows (`&mut T`). These are references with checked lifetimes, not raw pointers.

Raw pointers must remain a separate low-level feature. Candidate syntax such as `*T` is not approved by this RFC.

Before pointer syntax is implemented, the language must define:

- nullable versus non-null values;
- mutable versus immutable access;
- dereference rules;
- pointer provenance and validity;
- lifetime and ownership boundaries;
- whether pointer arithmetic exists;
- how unsafe operations are marked and restricted;
- C ABI interoperability and platform-width behavior.

No arbitrary pointer access should be accepted merely because the parser can recognize a token.

## 5. Compatibility and rollout

- YLang 2.3 remains the stable compatibility line.
- All redesign work happens on an experimental 2.4 branch.
- The compiler must not reinterpret old syntax in a way that changes existing 2.3 programs.
- If the new syntax replaces existing declarations, provide a migration guide and decide whether the release needs a major-version boundary before calling it stable.
- Editor syntax definitions, examples, diagnostics, documentation, and tests must move with the grammar.

## 6. Implementation sequence

1. Approve the syntax decisions and update the grammar documentation.
2. Add lexer tokens for new keywords without removing old keywords prematurely.
3. Add parser support behind an explicit 2.4 development gate.
4. Add AST representation and semantic checks.
5. Update C code generation only after the AST and type rules are stable.
6. Add positive and negative tests for each syntax form.
7. Update editor support and migration documentation.
8. Run the complete existing test suite to detect regressions.

## 7. Open decisions requiring approval

Approved decision: local `let` and `const` declarations require an explicit type annotation. Type inference is not supported. Examples: `let age: int = 16;` and `const name: string = "YLang";`.
- Should type inference be allowed for local `let` declarations?
- Is `[T]` the preferred dynamic-array notation?
- Should fixed arrays use `T[N]`, `[T; N]`, or retain the existing syntax?
- Should slices use `&[T]`?
- Which memory model and raw-pointer syntax should 2.4 adopt?

## 8. Acceptance criteria

This RFC is ready for implementation only when the open decisions above are resolved and the resulting grammar is documented. Syntax support is not complete until parsing, type checking, diagnostics, C code generation, tests, and editor tooling agree on the same rules.
