# Structs: Grouping Related Data

A point has two coordinates; a user has an identifier and a name. Keeping related values in unrelated variables makes programs harder to read. A struct gives those values one named type.

YLang 2.4 supports explicit field types, positional construction, field access, nested field access, and structs as function parameters and return values. This chapter explains that model and its ownership boundary.

## 1. Define a type

~~~ylang
struct Point {
    int x;
    int y;
}
~~~

The struct keyword starts the declaration. Point is the new type name. The braces contain fields, each written as a type followed by a name and a semicolon. Declare a struct before using it; its fields must have valid non-void types.

A struct is a data type, not a class. Methods, inheritance, and generic structs are not part of the shipped 2.4 subset.

## 2. Construct values positionally

~~~ylang
let Point origin = Point(2, 7);
~~~

The first argument initializes x and the second initializes y. Construction follows field declaration order, and the compiler checks the argument count and types. Named constructor arguments and field defaults are not supported.

## 3. Read fields and use structs in functions

~~~ylang
struct Point {
    int x;
    int y;
}

fn Point shift_x(point: Point, distance: int) {
    return Point(point.x + distance, point.y);
}

fn int main() {
    let Point origin = Point(2, 7);
    let Point shifted = shift_x(origin, 3);
    print(shifted.x, ",", shifted.y);
    return 0;
}
~~~

Expected output:

~~~text
5,7
~~~

Trace the value: Point(2, 7) creates x = 2 and y = 7. shift_x receives that value, calculates a new x coordinate, and returns a new Point. The caller reads the returned fields using the dot operator.

Non-owning structs have ordinary value assignment. They can be passed to and returned from functions. Nested field access is supported when the nested struct types are declared.

## 4. Mutate fields through a mutable root

~~~ylang
struct Point {
    int x;
    int y;
}

fn int main() {
    mut point: Point = Point(2, 7);
    point.x = 10;
    point.y = point.y + 1;
    print(point.x, ",", point.y);
    return 0;
}
~~~

Expected output:

~~~text
10,8
~~~

Field assignment requires the named root struct variable to be mutable. Fields do not have independent mutability declarations. Reading a field does not require a mutable binding.

## 5. Owning structs

A struct that contains an owned_string field directly or through another owning struct is itself an owning struct.

~~~ylang
struct User {
    owned_string name;
    int id;
}

fn User make_user() {
    let name: owned_string = string.own("Ada");
    return User(move(name), 42);
}

fn int main() {
    let user: User = make_user();
    print(user.id, user.name);
    return 0;
}
~~~

The owned string is transferred into User with move(name). Passing an owning struct by value transfers ownership. Returning a named owning local requires return move(local). Reading an owning field gives a borrowed view, not a second owner. The compiler generates recursive cleanup at scope exit and on return, break, and continue.

Do not shallow-copy an owning struct, assign it wholesale, or move an owned field out of it. Transfer the whole value. This ownership and cleanup behavior is part of the C-backend subset.

## 6. Limits

The 2.4 subset excludes recursive by-value layouts, methods, inheritance, generic structs, field defaults, named constructor arguments, fixed arrays of owning structs, global owning structs, dynamic-array fields, and tuples containing owned values. Owning structs cannot be wholly replaced or partially moved out.

A struct groups data; it does not imply a class system or unrestricted aggregate ownership.

## One integrated exercise: update a 2D position

Create position.yl.

1. Declare Point with integer fields x and y.
2. Write a function that accepts a Point and an integer horizontal offset, then returns a new Point.
3. In main, construct Point(4, 6).
4. Apply an offset of 5 and print the resulting fields separated by a comma.
5. Return 0 from main.

Expected output:

~~~text
9,6
~~~

Acceptance criteria: declare the struct before using it; construct fields in declaration order; return a new Point rather than mutating the caller's value; print exactly the two resulting coordinates.

## Summary

- A struct groups named, explicitly typed fields.
- Construction is positional and follows declaration order.
- Use the dot operator to read fields; mutation requires a mutable root variable.
- Non-owning structs use value semantics; owning structs transfer ownership and are cleaned up recursively.
- Methods, inheritance, and generic structs are outside this 2.4 subset.

Next, learn about [unit enums](enums.md), or consult the [Structs reference](reference/STRUCTS.md).
