# YLang compiler error codes

YLang diagnostics include stable codes to help users search documentation and report bugs. Wording can improve between releases; documented meanings should remain stable.

## Lexing and parsing

| Code | Meaning | What to do |
|---|---|---|
| E1001 | The lexer encountered an invalid token or character. | Check the reported character and nearby syntax; use a token supported by the language. |

| Code | Meaning | What to do |
|---|---|---|
| E1003 | An expression was expected but the current token cannot start one. | Check the preceding operator and use a supported expression. |
| E1015 | `print()` has no arguments. | Pass at least one value, such as `print("");`. |
| E1016 | Unknown standard-library namespace. | Use a documented namespace such as `math`, `string`, `io`, `path`, or `image`. |
| E1017 | Expression nesting exceeds the parser's supported depth. | Simplify deeply nested parentheses, unary operators, or call/index expressions. |
| E1018 | Statement nesting exceeds the parser's supported depth. | Reduce deeply nested blocks and control-flow statements. |
| E1019 | Code generation reached its maximum statement depth. | Simplify deeply nested control-flow statements. |
| E1020 | Malformed import declaration or path. | Use `from "./module.yl" import name;`. |
| E1022 | Imported source file could not be resolved or read. | Check the path relative to the importing file. |
| E1023 | Circular module dependency. | Break the import cycle. |
| E1024 | Imported function or global does not exist. | Check the target module declarations and spelling. |
| E1025 | Imported name is duplicated, ambiguous, or conflicts with a local declaration. | Import each name once and avoid local name conflicts. |
| E1026 | An imported module defines or imports the program entry point. | Keep `main()` in the root program file. |
| E1027 | Maximum module import depth exceeded. | Keep import chains at or below 256 modules. |
| E1028 | Maximum module count exceeded. | Keep a program at or below 1,024 loaded source modules. |
| E1029 | Total root and imported source exceeds 64 MiB. | Split the project into smaller source modules. |

## Types, names, and expressions

| Code | Meaning | What to do |
|---|---|---|
| E2001 | Assignment or initializer type mismatch. | Match the declared type or use an explicit conversion. |
| E2002 | Unknown type name. | Use a declared or built-in type. |
| E2004 | Duplicate name in one scope. | Rename or remove the duplicate declaration. |
| E2005 | `void` used in a value position. | Use a value type, or remove the value where appropriate. |
| E2010 | Integer literal is outside the signed 64-bit range. | Use a representable integer. |
| E2011 | Floating-point literal is invalid or out of range. | Use a finite float literal. |
| E2012 | Character literal is not one byte. | Use one ASCII byte or an escape. |
| E2014 | Function calls or assignments appear in an f-string interpolation. | Compute the value before interpolating it. |
| E2015 | A string literal or f-string text contains a NUL byte. | Use a byte buffer for binary data; keep string values NUL-free. |
| E2020 | Unknown variable name. | Declare the variable or correct its spelling. |
| E2021 | Variable may be read before initialization. | Assign it on every control-flow path before reading it. |
| E2022 | Assignment to a `const` variable. | Keep constants immutable. |
| E2023 | Assignment used as a nested value expression. | Keep assignment as a statement. |
| E2027 | Invalid array operation or indexing target. | Index a supported array with an integer index. |
| E2029 | An array is used as a value without an index. | Index the array or pass it to a function parameter that explicitly accepts an array. |
| E2030 | Unary minus used with a non-numeric value. | Negate an `int` or `float`. |
| E2031 | Logical negation used with a non-boolean value. | Use a `bool` expression. |
| E2032 | Logical operators require boolean operands. | Use boolean expressions on both sides. |
| E2034 | Numeric operation uses incompatible operand types. | Convert explicitly so the numeric types match. |
| E2035 | Ordered comparison uses incompatible types. | Compare matching numbers, chars, or strings. |
| E2036 | Equality operands are incompatible or are unsupported struct values. | Compare matching comparable values; struct equality is not implemented. |
| E2040 | Unknown function name. | Check spelling or define the function. |
| E2041 | Wrong number of user-defined function arguments. | Match the function's declared parameter count. |
| E2042 | Function argument type mismatch. | Match each argument to the expected type. |
| E2043 | Duplicate function definition in one module. | Keep one definition per function name in a module. |
| E2044 | A string standard-library function received a non-string argument. | Pass strings. |
| E2045 | An explicit conversion received an unsupported source type. | Check the conversion function's accepted input type. |
| E2050 | `print` received a `void` expression. | Print a value, or change the function to return one. |
| E2051 | An `if`, `while`, or `for` condition is not boolean. | Use a boolean expression. |
| E2052 | `break` appears outside a loop/switch or `continue` appears outside a loop. | Place `break` inside a loop or switch, and `continue` inside a loop. |
| E2053 | A non-void function return omits a value. | Return a value of the declared type. |
| E2054 | A void function returns a value. | Use `return;` or change the return type. |
| E2055 | Function return type mismatch. | Return the declared type. |
| E2056 | Global initializer is not a constant expression. | Use a constant initializer or initialize inside a function. |
| E2057 | `match` does not receive a user-defined enum. | Match a declared enum value. |
| E2058 | A `match` arm uses a different enum type. | Use variants from the matched enum. |
| E2059 | Duplicate enum variant in a `match`. | Keep one arm per enum variant. |
| E2060 | Program has no `main()` function. | Define the program entry point. |
| E2061 | Invalid `main()` signature. | Use no parameters and return `int` or `void`. |
| E2062 | A non-void function path can end without returning. | Return a value on every supported path. |
| E2063 | Enum `match` is not exhaustive. | Add an arm for every variant. |
| E2064 | `match` input contains a call or assignment. | Store the value in a variable before matching. |
| E2070 | A struct declaration conflicts with an existing struct or enum name. | Choose a unique name for the struct. |
| E2071 | Duplicate struct field name. | Use a unique field name. |
| E2072 | Unsupported struct field type. | Use a field type supported by the experimental struct feature. |
| E2073 | Struct has no supported fields. | Add at least one supported field. |
| E2074 | Wrong number of struct constructor arguments. | Pass one value per field. |
| E2075 | Struct field initializer type mismatch. | Match arguments to declared field types. |
| E2076 | Member access target is not a struct. | Access a field on a value of a declared struct type. |
| E2077 | Unknown struct field. | Correct the field name or declaration. |
| E2078 | Unsupported struct assignment target. | Assign to a supported named struct variable's field. |
| E2079 | Direct printing of struct values is unsupported. | Print individual fields. |
| E2080 | Unknown variant for an enum type. | Use a variant declared by that enum. |
| E2081 | Duplicate enum type name in a module. | Use a unique enum name. |
| E2082 | Duplicate variant in an enum declaration. | Declare each variant only once. |
| E2083 | Empty enum declaration. | Declare at least one variant. |
| E2084 | A `match` arm does not name an enum variant. | Write a valid enum variant in every arm. |
| E2085 | Wrong number of GUI function arguments. | Follow the GUI function's documented signature. |
| E2086 | Conversion function received the wrong number of arguments. | Pass exactly one argument. |
| E2087 | `length` received the wrong number of arguments. | Pass one array argument. |
| E2088 | Standard-library function received the wrong number of arguments. | Follow the function's documented signature. |
| E2089 | Unknown GUI function. | Check the GUI namespace API documentation. |
| E2090 | GUI function argument type mismatch. | Pass values of the types required by the GUI API. |
| E2091 | Direct printing of enum values is unsupported. | Compare variants and print a string label. |
| E2092 | Assignment target is unknown or unsupported. | Assign to a declared mutable variable, array element, or supported struct field. |
| E2093 | Increment operator has an invalid target. | Use `++` on a mutable numeric variable or supported struct field. |
| E2094 | Function parameter expects an array argument. | Pass a declared array variable of the expected element type. |
| E2095 | `+=` target is not an `int` or `float`. | Use `+=` only with numeric variables or fields. |
| E2096 | `length` received a non-array value. | Pass a declared array to `length`. |
| E2097 | Wrong number of math function arguments. | Match the math function's documented arity. |
| E2098 | Math function argument is not a `float`. | Use a float literal or explicitly convert an integer with `to_float`. |
| E2099 | Function array argument has the wrong element type. | Pass an array whose element type matches the parameter. |
| E2130 | Unknown Voice function. | Check the `voice.*` API documentation. |
| E2131 | Wrong number of Voice function arguments. | Follow the Voice function's documented signature. |
| E2132 | Voice function argument type mismatch. | Pass values of the types required by the Voice API. |
| E2133 | Binary I/O argument type mismatch. | Pass a string path, integer offset/value, or integer stream handle as documented. |
| E2134 | Invalid fixed-width integer or byte conversion argument. | Pass one integer value to a fixed-width constructor; the runtime checks whether it fits the target type. |
| E2135 | Binary buffer is not a byte array. | Pass a named `byte[]` variable to a buffer or streaming operation. |
| E2155 | Bitwise operator operands are not valid `int` values. | Use `&`, `|`, `^`, `<<`, and `>>` with two integer operands, or `~` with one integer operand. Shift counts must be 0–63. |
| E2170 | Raw pointer offset is outside an `unsafe` block. | Place `ptr.offset(...)` inside `unsafe { ... }` and ensure the result stays within the same object or one-past it. |
| E2180 | `switch` selector is not a supported integer or enum type. | Use `int`, `byte`, a supported fixed-width integer through `u32`, or a declared enum. |
| E2181 | A `switch` contains more than one `default` arm. | Keep at most one `default:` label. |
| E2182 | A `switch` case label is incompatible with its selector. | Use a constant integer for an integer selector or a variant from the same enum. |
| E2183 | A `switch` case label is not a compile-time integer constant. | Use an integer literal, constant integer expression, or enum variant. |
| E2184 | A `switch` case value is outside the selector type's range. | Choose a representable value for the selector type. |
| E2185 | A `switch` case value is duplicated. | Give each case a distinct constant value. |

Runtime arithmetic and bounds failures currently use descriptive text rather than compiler error codes. Runtime source line and function attribution are not yet implemented.


## Additional diagnostics emitted by the 2.4 compiler

The compiler currently emits the following additional stable codes. Some codes intentionally cover several closely related checks; the exact diagnostic text distinguishes the failing case. These entries document existing codes only: no code is renumbered or reassigned.

| Code | Diagnostic meaning(s) | What to do |
|---|---|---|
| E1002 | Expected 'case' or 'default' in switch body. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E1004 | The left side of an assignment must be a variable, field, array element, or dereferenced mutable reference. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E1005 | Only imports, global declarations, and function definitions are allowed at file scope. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E1010 | Invalid f-string. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E1011 | Unmatched '}' in f-string. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E1012 | Unclosed interpolation in f-string. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E1013 | Empty f-string interpolation. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E1014 | Unexpected token in f-string expression. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2003 | A standard-library namespace member must be called.; An immutable binding must be initialized at declaration. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2013 | A void expression cannot be inserted into an f-string.; This aggregate value cannot be inserted into an f-string. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2016 | Invalid Unicode escape sequence in f-string.; Array length must be a positive compile-time integer literal.; An array declaration cannot specify its length twice. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2017 | Immutable arrays are not supported yet. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2018 | An array declaration requires an initializer in this release. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2019 | An array literal requires an array declaration. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2024 | An array literal must contain at least one element. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2025 | All array elements must have the same type. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2026 | Only named fixed-size arrays can be indexed. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2028 | Array indices must have type int. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2033 | Fixed-width modulo operands require the same integer type.; The '%' operator requires two int operands. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2037 | Whole-array assignment is not supported. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2038 | Array declarations require an array literal initializer. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2039 | Fixed-size array length does not match its initializer. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2100 | Incorrect number of random function arguments. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2101 | This random function requires integer arguments. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2110 | This value was already moved and cannot be used again. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2111 | move() expects exactly one owned value variable. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2112 | move() currently requires a named owned value.; move() requires a supported owned string, owning struct, or Array<int> variable. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2113 | move() cannot transfer a global or a borrowed string parameter. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2114 | A binding cannot be moved into itself. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2115 | Struct field initialization would copy ownership.; Assigning an owned_string variable would copy ownership.; Passing an owned_string variable copies ownership.; Passing an owning struct variable copies ownership.; Initializing an owned array element from another variable copies ownership.; Initializing an owned_string from another variable copies ownership.; Initializing an owning struct from another variable copies ownership. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2116 | Returning an owned_string variable copies ownership.; Returning an owning struct variable copies ownership. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2118 | Whole owning structs cannot be reassigned in this stage.; Owning array elements cannot be replaced in this ownership stage.; Fixed-size arrays of owning structs are not supported yet.; Global bindings cannot own heap-managed values yet.; Global owned_string values are not supported yet.; Arrays of owned_string parameters are not supported yet.; Arrays of owning struct parameters are not supported yet. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2119 | This owned_string temporary would lose its owner. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2120 | borrowed_string can only be used as a function parameter type.; A borrowed_string cannot be returned.; Arrays of borrowed_string parameters are not supported. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2123 | await requires an http_task handle. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2124 | http.cancel expects exactly one task handle. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2125 | http.cancel requires an http_task handle. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2150 | Unknown HTTP streaming function.; Incorrect number of JSON arguments. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2151 | Invalid argument type for HTTP streaming function.; JSON argument type mismatch. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2152 | Unknown TUI function. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2153 | Incorrect number of TUI arguments. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2154 | TUI argument type mismatch. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2160 | Only the C calling convention is supported by FFI. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2161 | Unsupported C ABI return type. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2162 | Unsupported C ABI parameter type. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2163 | A raw pointer cannot target void, null, owned values, or types containing owned storage. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2164 | Pointer address creation expects exactly one addressable place.; Raw pointers require a named variable or field with a non-owning storable type. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2165 | A mutable raw pointer requires a mutable source place. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2166 | ptr.deref expects exactly one raw pointer.; ptr.deref requires a raw pointer. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2167 | Raw pointer dereference is only allowed inside unsafe.; Raw pointer writes are only allowed inside unsafe. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2168 | ptr.write expects a mutable pointer and a matching value.; ptr.write requires a mutable raw pointer.; ptr.write value type must exactly match the pointer's pointee type. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2169 | ptr.offset expects a raw pointer and an int offset.; ptr.offset requires a raw pointer and an int offset. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2171 | A tuple type must contain at least two element types.; This type cannot currently be stored in a tuple.; A tuple type cannot contain more than 64 element types. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2172 | Tuple element access requires a non-negative decimal index.; Tuple element index is too large.; Tuple element index is out of range.; A tuple literal must contain at least two values.; This tuple has too many elements.; A null literal needs an explicit raw-pointer type context and cannot be inferred inside a tuple.; A void expression cannot be stored in a tuple.; This owning or borrowed value cannot currently be stored in a tuple. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2173 | Tuple elements are accessed by numeric index.; Tuple element index is out of range. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2174 | Type nesting exceeds the maximum supported depth of 64. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2175 | Array<T> currently supports int elements only. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2176 | Unknown dynamic array operation.; Incorrect number of dynamic array arguments.; array.new expects an int initial capacity.; This array operation requires a named Array<int> owner.; Array indices, lengths, and Array<int> values must have type int. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2177 | Assigning an Array<int> variable copies ownership.; Function parameter expects Array<int>.; Passing an Array<int> variable copies ownership.; Initializing Array<int> from another variable copies ownership.; Returning an Array<int> variable copies ownership. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2178 | Array<int> bindings cannot be reassigned.; Global Array<int> owners are not supported.; Array<int> struct fields are not supported yet. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2179 | Mutating an Array<int> requires a mutable binding. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2190 | A reference must point to a concrete value type. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2192 | Cannot access an owner while it is mutably borrowed. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2193 | A borrow expression requires a local reference initializer or synchronous call argument. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2194 | Borrowing requires a named variable, field, or indexed element.; Borrowing requires an initialized local variable. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2195 | Cannot mutably borrow an immutable binding. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2196 | Mutable borrow conflicts with an existing borrow. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2197 | Shared borrow conflicts with an active mutable borrow. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2198 | Safe dereference requires a YLang reference. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2199 | Cannot move a value while it is borrowed. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2200 | Cannot assign to a value while it is borrowed. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2201 | Cannot write through a shared reference. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2202 | References cannot be stored in global bindings. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2203 | Functions cannot return safe references in this stage. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2204 | Reference bindings cannot be reassigned in this stage. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2206 | A function call cannot receive overlapping exclusive references. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2207 | Cannot mutate or free an Array<int> while it is borrowed. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2208 | Cannot replace this owning storage through a reference yet. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2209 | Nested reference storage is not supported.; Nested reference parameters are not supported. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2210 | Cannot initialize an owning struct field from borrowed storage.; Cannot assign borrowed storage into an owning binding.; Cannot pass a borrowed reference value to an owning parameter.; Cannot initialize an owner from a borrowed reference value.; Cannot initialize an owning array element from a borrowed value.; Cannot return an owning value borrowed through a reference. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2211 | Mutable element borrows are not supported for owning arrays yet. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
| E2212 | Cannot use a mutable reference while it is reborrowed as shared. | Correct the construct described by the diagnostic; the compiler's message is the authoritative context for this code. |
