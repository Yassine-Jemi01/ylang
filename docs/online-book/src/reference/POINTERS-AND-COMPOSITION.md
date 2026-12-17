# YLang 2.4 Pointer and Trait Design

Status: this branch adds generalized raw-pointer support to the YLang 2.4 C backend. Pointer types are interned by pointee type and mutability, with scalar, enum, struct, tuple, string-view, and nested-pointer pointees. Generic functions/types, traits, and `impl` remain separate unfinished work; this document does not claim those features are implemented.

This proposal extends YLang's existing C-backed model without turning it into an object-oriented runtime. The guiding rule is: **data layout, ownership, dispatch, and allocation must remain visible in source code.**

## 1. Design goals

- Keep the C-like cost model: predictable layout, direct calls, no implicit heap allocation, and no hidden object headers.
- Make common pointer use practical across built-in, user-defined, and composite types.
- Keep raw pointer operations explicitly unsafe.
- Prefer composition and small interfaces over class inheritance.
- Preserve a straightforward C backend and readable generated C.
- Reject features that require an implicit runtime or unclear ownership.

## 2. General raw pointers

### Type syntax

The supported pointer type grammar is recursive:

```yl
*T
*mut T
**T
**mut T
```

Examples use the current C-style struct field declarations and positional constructors:

```yl
let count: int = 7;
let read_only: *int = ptr.address_of(count);

let mut score: int = 10;
let writable: *mut int = ptr.address_of_mut(score);

struct Vec2 {
    float x;
    float y;
}

let mut point: Vec2 = Vec2(1.0, 2.0);
let point_ptr: *Vec2 = ptr.address_of(point);
```

The compiler interns pointer types by the pair `(pointee type, mutability)`, rather than adding a new enum constant for every pointed-to type. Pointer-to-pointer types are ordinary recursive pointer types, subject to the existing maximum type nesting limit.

### Mutability and conversions

- `*T` is a read-only view through that pointer.
- `*mut T` permits writes through that pointer.
- `*mut T` may coerce to `*T` for the same exact `T`.
- `*T` never coerces to `*mut T`.
- No implicit casts between different pointee types.
- Any reinterpretation/cast between unrelated pointer types must use a clearly named explicit unsafe operation, not a normal cast.
- Pointer equality compares addresses; ordering comparisons are not supported in the current subset.

### Null and operations

`null` is valid for any raw pointer type when context determines the pointee type. It remains invalid for non-pointer values. Context is provided by a typed pointer binding, a pointer parameter, a pointer return type, a pointer comparison, or `ptr.write` when the pointee is itself a pointer. A tuple literal does not propagate the type of its eventual destination into individual elements: bind a null pointer to a typed local first, then place that local in the tuple.

The API remains explicit and typed:

```yl
unsafe {
    let value: int = ptr.deref(read_only);
    ptr.write(writable, 11);
    let next: *mut int = ptr.offset(writable, 1);
}
```

The API infers the result type from the pointer. `ptr.deref(*T)` returns `T`; `ptr.write(*mut T, T)` stores a value whose type exactly matches `T`; `ptr.offset(*T, int)` returns the same pointer type and uses C element-scaled pointer arithmetic. Address creation accepts named variables and struct/tuple fields, never temporaries. Null checks can trap null use, but cannot prove lifetime, provenance, alignment, aliasing, or bounds. Those remain the caller's responsibility inside `unsafe`.

### Address-of

- `ptr.address_of(value)` returns `*T`.
- `ptr.address_of_mut(value)` returns `*mut T` and requires a mutable place.
- Taking an address does not extend the source lifetime.
- The implementation accepts named local/global variables and struct or tuple fields only; temporary expressions are rejected.

### C representation

The backend emits typed pointer aliases using the C representation selected for `T`. It preserves const qualification at each pointer level, including pointer-to-pointer and pointer-to-string cases; it does not use unrelated-pointer casts to silence compiler warnings.

## 3. YLang composition: explicit behavior instead of OOP

YLang should not add classes, inheritance, implicit constructors, or automatic virtual dispatch. The proposed model keeps plain data, explicit functions, and compile-time traits. It does not add a class hierarchy or runtime object model.

### Data stays plain

`struct` describes layout only:

```yl
struct Position {
    float x;
    float y;
}

struct Velocity {
    float x;
    float y;
}

struct Player {
    Position position;
    Velocity velocity;
    i32 health;
}
```

A struct has no hidden base pointer, vtable, reference counter, or constructor call.

### Behavior stays explicit

An `impl` block groups functions associated with a type. It does not create an object model:

```yl
impl Player {
    fn void damage(self: &mut Player, amount: i32) {
        self.health = self.health - amount;
    }

    fn bool alive(self: &Player) {
        return self.health > 0;
    }
}
```

The call `player.alive()` is syntax sugar for a direct function call. The first implementation may require explicit receiver parameters and lower method calls to ordinary functions. No dynamic dispatch is implied.

### Traits are compile-time only

A `trait` declares required operations. A type implements it explicitly with `impl Trait for Type`; no runtime table or implicit virtual dispatch is emitted:

```yl
trait Measurable {
    fn float measure(self: &Self);
}

impl Measurable for Circle {
    fn float measure(self: &Circle) {
        return 3.14159 * self.radius * self.radius;
    }
}
```

Generic functions, structs, and enums may constrain type parameters by traits. The 2.4 implementation must use compile-time validation and static dispatch through monomorphization or compile-time specialization; runtime vtables and implicit heap allocation are not acceptable substitutes.

The approved operator traits are `Add`, `Sub`, `Mul`, `Div`, `Mod`, `Eq`, and `Ord`. Indexing may be overloaded through `Index` and `IndexMut`; all index operations retain mandatory bounds checks, and neither trait may bypass ownership, borrowing, or `unsafe` rules.

### Composition is fields plus functions

Reuse data by embedding named fields, and reuse behavior by calling ordinary functions or satisfying traits. There is no implicit multiple inheritance, member conflict resolution, or hidden delegation:

```yl
struct Transform {
    Position position;
    Velocity velocity;
}

fn void move_transform(transform: &mut Transform, dt: float) {
    transform.position.x = transform.position.x +
        transform.velocity.x * dt;
    transform.position.y = transform.position.y +
        transform.velocity.y * dt;
}
```

This is intentionally boring at runtime: a struct is a C struct and a function is a C function.

## 4. Implementation status for YLang 2.4

The frozen 2.4 candidate already implements and tests:

1. Interned typed raw-pointer types keyed by pointee type and mutability, including recursive nested pointers.
2. `ptr.address_of`, `ptr.address_of_mut`, `ptr.deref`, `ptr.write`, and `ptr.offset` for scalar/fixed-width values, enums, non-owning structs and tuples, string views, HTTP task/stream handles, and nested raw pointers.
3. Addressing named local/global values and struct/tuple fields; temporary addresses, owned storage, dynamic arrays, and pointers to aggregates containing owned storage are rejected.
4. Contextual typed `null`, pointer equality, exact-pointee type checking, and the one-way `*mut T` to `*T` view conversion.
5. Typed C aliases, nested const qualification, null traps, left-to-right intrinsic argument evaluation, GCC/Clang execution, negative diagnostics, and sanitizer coverage.

Raw-pointer dereference, write, and offset remain explicitly `unsafe`. This is not a lifetime, provenance, alignment, bounds, or alias checker. Safe lexical references `&T` / `&mut T` are a separate promoted subset with their own conservative borrow checks.

The following remain deferred: pointer formatting, unrelated-pointer casts, automatic safety analysis, generic functions/types, traits, `impl` blocks, associated functions, and operator overloading. These proposals do not expand the frozen 2.4 release contract.

## 5. Non-goals for this milestone

- Garbage collection or reference counting.
- Automatic ownership transfer through raw pointers.
- Rust-level borrow checking claims.
- Implicit allocation, constructors, destructors, or object headers.
- Class inheritance, dynamic dispatch by default, or reflection.
- Arbitrary pointer arithmetic outside `unsafe`.
- Promising that a null check makes a dangling pointer safe.

## 6. Acceptance criteria

The work is not complete merely because `*T` parses. It must include semantic tests, generated-C inspection, GCC and Clang execution tests, negative diagnostics, nested pointer tests, struct/enum pointer tests, null traps, and sanitizer runs. Documentation must clearly distinguish raw pointers, references, and owned values.
