#!/bin/sh
set -eux

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"
python3 tests/check_english_diagnostics.py
python3 tests/check_error_code_catalog.py
python3 -m unittest discover -s tests -p 'test_sdl2_mixer_config.py' -v

EXPECTED_VERSION=$(cat VERSION)
./build/ylang --version | grep -Fq "$EXPECTED_VERSION"


# Terminal input prompts are optional; legacy prompted calls remain supported.
cat > build/terminal-optional-prompts.yl <<'EOF'
fn int main() {
    let name: owned_string = terminal.read_line();
    let age: int = terminal.read_int();
    let score: float = terminal.read_float();
    let confirmed: bool = terminal.read_bool();
    print(name, age, score, confirmed);
    return 0;
}
EOF
./build/ylang check build/terminal-optional-prompts.yl >/dev/null
./build/ylang build build/terminal-optional-prompts.yl -o build/terminal-optional-prompts >/dev/null
printf 'Yassine\n16\n12.5\nyes\n' | ./build/terminal-optional-prompts > build/terminal-optional-prompts.out
[ "$(cat build/terminal-optional-prompts.out)" = "Yassine 16 12.5 true" ]

cat > build/terminal-prompt-compatibility.yl <<'EOF'
fn int main() {
    let age: int = terminal.read_int("Age: ");
    print(age);
    return 0;
}
EOF
./build/ylang build build/terminal-prompt-compatibility.yl -o build/terminal-prompt-compatibility >/dev/null
printf '16\n' | ./build/terminal-prompt-compatibility > build/terminal-prompt-compatibility.out
[ "$(cat build/terminal-prompt-compatibility.out)" = "$(printf 'Age: 16')" ]

# Typed input aliases use the same validated readers and optional prompt path.
cat > build/input-api.yl <<'EOF'
fn int main() {
    let age: int = input.int();
    let score: float = input.float("Score: ");
    let name: owned_string = input.string();
    let confirmed: bool = input.bool("Continue? ");
    print(age, score, name, confirmed);
    return 0;
}
EOF
./build/ylang check build/input-api.yl >/dev/null
./build/ylang build build/input-api.yl -o build/input-api >/dev/null
printf '16\n12.5\nYassine\nyes\n' | ./build/input-api > build/input-api.out
[ "$(cat build/input-api.out)" = "$(printf 'Score: Continue? 16 12.5 Yassine true')" ]

cat > build/input-too-many-prompts.yl <<'EOF'
fn int main() {
    input.int("Age: ", "Extra");
    return 0;
}
EOF
if ./build/ylang check build/input-too-many-prompts.yl > build/input-too-many-prompts.out 2>&1; then
    echo "FAIL: input.int accepted more than one prompt" >&2
    exit 1
fi
grep -Fq "input.int accepts zero arguments or one optional prompt" build/input-too-many-prompts.out

cat > build/terminal-too-many-prompts.yl <<'EOF'
fn int main() {
    terminal.read_int("Age: ", "Extra");
    return 0;
}
EOF
if ./build/ylang check build/terminal-too-many-prompts.yl > build/terminal-too-many-prompts.out 2>&1; then
    echo "FAIL: terminal.read_int accepted more than one prompt" >&2
    exit 1
fi
grep -Fq "accepts zero arguments or one optional prompt" build/terminal-too-many-prompts.out


# Symbolic logical operators retain short-circuit expression semantics.
cat > build/logical-operators.yl <<'EOF'
fn int main() {
    if (true && !false || false) {
        print("logical-operators-ok");
        return 0;
    }
    return 1;
}
EOF
./build/ylang build build/logical-operators.yl -o build/logical-operators
./build/logical-operators > build/logical-operators.out
grep -Fxq "logical-operators-ok" build/logical-operators.out
./build/ylang --help > build/help.out
./build/ylang check --help > build/check-help.out
grep -q 'ylang check' build/check-help.out
grep -q 'ylang check' build/help.out
grep -q 'ylang debug' build/help.out
grep -Fq "YLang v${EXPECTED_VERSION} — compiled language toolchain" build/help.out
./build/ylang check examples/type-conversions.yl >/dev/null
if ./build/ylang check examples/type-conversions.yl --cc clang > build/check-cc.out 2>&1; then
    echo "FAIL: check silently accepted an unused --cc option" >&2
    exit 1
fi
grep -Fq -- "--cc is only supported by build and debug" build/check-cc.out
if ./build/ylang build examples/type-conversions.yl -o "" > build/empty-output-path.out 2>&1; then
    echo "FAIL: build accepted an empty output path" >&2
    exit 1
fi
grep -Fq -- "-o needs a non-empty output path" build/empty-output-path.out
if ./build/ylang build examples/type-conversions.yl -o build/first -o build/second > build/duplicate-output-option.out 2>&1; then
    echo "FAIL: build accepted duplicate -o options" >&2
    exit 1
fi
grep -Fq -- "-o may be specified only once" build/duplicate-output-option.out
./build/ylang build examples/type-conversions.yl -o build/test-type-conversions >/dev/null
./build/test-type-conversions > build/type-conversions.out
diff -u tests/expected-type-conversions.txt build/type-conversions.out

# Native builds publish atomically: failed compiler runs must preserve the old executable.
mkdir -p build/failing-compiler
printf '#!/bin/sh\nexit 1\n' > build/failing-compiler/gcc
chmod +x build/failing-compiler/gcc
mkdir -p build/atomic-c-output-dir
printf 'old-output\n' > build/atomic-c-output-dir/executable
./build/ylang build examples/type-conversions.yl -o build/atomic-c-output-dir/executable >/dev/null
if PATH="$PWD/build/failing-compiler:$PATH" ./build/ylang build examples/type-conversions.yl -o build/atomic-c-output-dir/executable > build/atomic-c-fail.out 2>&1; then
    echo "FAIL: native build succeeded with a failing compiler" >&2
    exit 1
fi
grep -q 'native compilation failed' build/atomic-c-fail.out
./build/atomic-c-output-dir/executable > build/atomic-c-preserved.out
diff -u tests/expected-type-conversions.txt build/atomic-c-preserved.out
for staging_directory in build/atomic-c-output-dir/.ylang-tmp-*; do
    if [ -d "$staging_directory" ]; then
        echo "FAIL: native build left a private staging directory: $staging_directory" >&2
        find "$staging_directory" -maxdepth 3 -print >&2
        exit 1
    fi
done

# Exercise the maximum combined optional-library flag path without invoking a real linker.
mkdir -p build/fake-native-tools
cat > build/fake-native-tools/pkg-config <<'EOF'
#!/bin/sh
i=1
while [ "$i" -le 64 ]; do
    printf '%s ' "-DFAKE_DEPENDENCY_FLAG_$i"
    i=$((i + 1))
done
printf '\n'
EOF
cat > build/fake-native-tools/gcc <<'EOF'
#!/bin/sh
count=0
while [ "$#" -gt 0 ]; do
    if [ "$1" = "-o" ]; then
        shift
        printf 'fake native artifact\n' > "$1"
        chmod 755 "$1"
        printf '%s\n' "$count" > build/native-argv-count
        exit 0
    fi
    count=$((count + 1))
    shift
done
exit 2
EOF
chmod +x build/fake-native-tools/pkg-config build/fake-native-tools/gcc
./build/ylang check tests/native-flags-combined.yl >/dev/null
PATH="$PWD/build/fake-native-tools:$PATH" ./build/ylang build tests/native-flags-combined.yl -o build/native-flags-combined --cc gcc > build/native-flags-combined.out
test -s build/native-flags-combined
test "$(cat build/native-argv-count)" -gt 200
grep -q 'Build succeeded: build/native-flags-combined' build/native-flags-combined.out

# Optional runtime flags must be discovered in imported modules, not only the root file.
# The fake tools record the driver's native compiler arguments without linking anything.
mkdir -p build/fake-feature-tools
cat > build/fake-feature-tools/pkg-config <<'EOF'
#!/bin/sh
printf '%s\n' '-lfake-optional'
EOF
cat > build/fake-feature-tools/gcc <<'EOF'
#!/bin/sh
{
    for argument in "$@"; do
        printf '%s\n' "$argument"
    done
} > build/optional-feature-imports-argv
while [ "$#" -gt 0 ]; do
    if [ "$1" = "-o" ]; then
        shift
        printf 'fake imported-feature artifact\n' > "$1"
        chmod 755 "$1"
        exit 0
    fi
    shift
done
exit 2
EOF
chmod +x build/fake-feature-tools/pkg-config build/fake-feature-tools/gcc
PATH="$PWD/build/fake-feature-tools:$PATH" ./build/ylang build tests/optional-feature-imports/main.yl -o build/optional-feature-imports-argv-probe --cc gcc >/dev/null
for feature_flag in YLANG_USE_JSON YLANG_USE_BINARY YLANG_USE_TUI YLANG_USE_VOICE YLANG_USE_HTTP; do
    grep -Fxq -- "-D${feature_flag}=1" build/optional-feature-imports-argv
done


# YLang 2.4 mutability contract: let is immutable, mut is explicitly reassignable.
cat > build/immutable-let.yl <<'EOF'
fn int main() {
    let count: int = 0;
    count = 1;
    return count;
}
EOF
if ./build/ylang check build/immutable-let.yl > build/immutable-let.out 2>&1; then
    echo "FAIL: 2.4 let binding unexpectedly allowed reassignment" >&2
    exit 1
fi
grep -Fq "Cannot assign to an immutable binding" build/immutable-let.out
cat > build/mutable-binding.yl <<'EOF'
fn int main() {
    mut count: int = 0;
    count = count + 1;
    count = count + 1;
    print(count);
    return 0;
}
EOF
./build/ylang build build/mutable-binding.yl -o build/mutable-binding >/dev/null
[ "$(./build/mutable-binding)" = "2" ]

cat > build/let-mut-binding.yl <<'EOF'
fn int main() {
    let mut count: int = 0;
    count = count + 1;
    count = count + 1;
    print(count);
    return 0;
}
EOF
./build/ylang build build/let-mut-binding.yl -o build/let-mut-binding >/dev/null
[ "$(./build/let-mut-binding)" = "2" ]

cat > build/bitwise-global-constants.yl <<'EOF'
let const int MASKED = 6 | 1 & 3;
let const int SHIFTED = 1 << 4;
let const int NESTED = (6 & 3) + (1 << 2);
let const int HIGH_BIT = 1 << 63;
let const int NEGATIVE_SHIFT = -8 >> 2;
fn int main() {
    print(MASKED, SHIFTED, NESTED, HIGH_BIT, NEGATIVE_SHIFT);
    return 0;
}
EOF
./build/ylang build build/bitwise-global-constants.yl -o build/bitwise-global-constants >/dev/null
[ "$(./build/bitwise-global-constants)" = "7 16 6 -9223372036854775808 -2" ]

cat > build/bitwise-operators.yl <<'EOF'
fn int main() {
    let int and_result = 6 & 3;
    let int or_result = 6 | 1;
    let int xor_result = 6 ^ 3;
    let int not_result = ~0;
    let int precedence_result = 6 | 1 & 3;
    let int shifted_left = 3 << 2;
    let int shifted_right = 32 >> 3;
    let int signed_shift_right = -8 >> 2;
    let int shift_precedence = 1 << 2 + 1;
    print(and_result, or_result, xor_result, not_result, precedence_result, shifted_left, shifted_right, signed_shift_right, shift_precedence);
    return 0;
}
EOF
./build/ylang build build/bitwise-operators.yl -o build/bitwise-operators >/dev/null
[ "$(./build/bitwise-operators)" = "2 7 5 -1 7 12 4 -2 8" ]

cat > build/invalid-shift-count.yl <<'EOF'
fn int main() {
    let int count = 64;
    let int invalid = 1 << count;
    print(invalid);
    return 0;
}
EOF
./build/ylang build build/invalid-shift-count.yl -o build/invalid-shift-count >/dev/null
if ./build/invalid-shift-count > build/invalid-shift-count.out 2>&1; then
    echo "FAIL: shift accepted a count outside 0..63" >&2
    exit 1
fi
grep -Fq "bitwise shift count must be between 0 and 63" build/invalid-shift-count.out

cat > build/invalid-constant-shift-count.yl <<'EOF'
fn int main() {
    let int invalid = 1 << 64;
    return invalid;
}
EOF
if ./build/ylang check build/invalid-constant-shift-count.yl > build/invalid-constant-shift-count.out 2>&1; then
    echo "FAIL: compile-time shift count outside 0..63 was accepted" >&2
    exit 1
fi
grep -Fq "Bitwise shift count is outside the valid range" build/invalid-constant-shift-count.out

cat > build/invalid-computed-shift-count.yl <<'EOF'
fn int main() {
    let int invalid = 1 << (32 + 32);
    return invalid;
}
EOF
if ./build/ylang check build/invalid-computed-shift-count.yl > build/invalid-computed-shift-count.out 2>&1; then
    echo "FAIL: computed constant shift count outside 0..63 was accepted" >&2
    exit 1
fi
grep -Fq "Bitwise shift count is outside the valid range" build/invalid-computed-shift-count.out



cat > build/invalid-bitwise-operands.yl <<'EOF'
fn int main() {
    let int invalid = 1 & 2.0;
    return invalid;
}
EOF
if ./build/ylang check build/invalid-bitwise-operands.yl > build/invalid-bitwise-operands.out 2>&1; then
    echo "FAIL: bitwise operator accepted a float operand" >&2
    exit 1
fi
grep -Fq "Bitwise operators '&', '|', and '^' require two int operands" build/invalid-bitwise-operands.out

cat > build/invalid-shift-operands.yl <<'EOF'
fn int main() {
    let int invalid = 1 << true;
    return invalid;
}
EOF
if ./build/ylang check build/invalid-shift-operands.yl > build/invalid-shift-operands.out 2>&1; then
    echo "FAIL: shift operator accepted a bool operand" >&2
    exit 1
fi
grep -Fq "Shift operators '<<' and '>>' require two int operands" build/invalid-shift-operands.out

cat > build/invalid-bitwise-complement.yl <<'EOF'
fn int main() {
    let int invalid = ~true;
    return invalid;
}
EOF
if ./build/ylang check build/invalid-bitwise-complement.yl > build/invalid-bitwise-complement.out 2>&1; then
    echo "FAIL: bitwise complement accepted a bool operand" >&2
    exit 1
fi
grep -Fq "Bitwise complement '~' requires an int operand" build/invalid-bitwise-complement.out




# Explicit fixed-size array types must agree with their initializer length.
cat > build/fixed-array-size.yl <<'EOF'
fn int main() {
    let values: int[3] = [10, 20, 30];
    print(values[0], values[2]);
    return 0;
}
EOF
./build/ylang build build/fixed-array-size.yl -o build/fixed-array-size >/dev/null
[ "$(./build/fixed-array-size)" = "10 30" ]
cat > build/invalid-fixed-array-size.yl <<'EOF'
fn int main() {
    let values: int[2] = [10, 20, 30];
    return 0;
}
EOF
if ./build/ylang check build/invalid-fixed-array-size.yl > build/invalid-fixed-array-size.out 2>&1; then
    echo "FAIL: fixed-size array accepted an initializer with the wrong length" >&2
    exit 1
fi
grep -Fq "Fixed-size array length does not match its initializer" build/invalid-fixed-array-size.out

# C ABI FFI v1: valid import, emitted prototype/call, static linking, and backend rejection.
mkdir -p build/ffi
cat > build/ffi/fixture.c <<'EOF'
#include <stdint.h>
int64_t yffi_add(int64_t left, int64_t right) { return left + right; }
EOF
${CC:-gcc} -std=c17 -Wall -Wextra -Wpedantic -c build/ffi/fixture.c -o build/ffi/fixture.o
ar rcs build/ffi/libylffi.a build/ffi/fixture.o
cat > build/ffi/program.yl <<'EOF'
extern "C" function yffi_add(int left, int right) -> int;
function main() -> int {
    print(yffi_add(20, 22));
    return 0;
}
EOF
./build/ylang check build/ffi/program.yl >/dev/null
./build/ylang emit-c build/ffi/program.yl -o build/ffi/generated.c >/dev/null
grep -Fq "int64_t yffi_add(int64_t" build/ffi/generated.c
grep -Fq "yffi_add(" build/ffi/generated.c
./build/ylang build build/ffi/program.yl -o build/ffi/program \
    --link-dir build/ffi --link-lib ylffi >/dev/null
test "$(./build/ffi/program)" = "42"

cat > build/ffi/unsupported.yl <<'EOF'
extern "C" function yffi_bad(owned_string value) -> int;
function main() -> int { return 0; }
EOF
if ./build/ylang check build/ffi/unsupported.yl > build/ffi/unsupported.out 2>&1; then
    echo "FAIL: unsupported FFI parameter type was accepted" >&2
    exit 1
fi
grep -Eq "E2162|Unsupported C ABI parameter type|array" build/ffi/unsupported.out

# Rust cdylib proof: Rust i64 values cross the same C ABI boundary as YLang int.
case "$(uname -s)" in
    Linux*)
        if command -v rustc >/dev/null 2>&1; then
            mkdir -p build/ffi/rust
            rustc --edition=2021 --crate-type cdylib --crate-name yffi_rust \
                tests/ffi/rust_add.rs -o build/ffi/rust/libyffi_rust.so
            ./build/ylang check tests/ffi-rust.yl >/dev/null
            ./build/ylang build tests/ffi-rust.yl -o build/ffi/rust/program \
                --link-dir build/ffi/rust --link-lib yffi_rust >/dev/null
            rust_output="$(LD_LIBRARY_PATH="$PWD/build/ffi/rust${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" \
                ./build/ffi/rust/program)"
            test "$rust_output" = "42"
        else
            echo "FAIL: Linux FFI proof requires rustc; install rustc in the CI toolchain." >&2
            exit 1
        fi
        ;;
    *)
        echo "SKIP: Rust cdylib integration is currently required on Linux CI only."
        ;;
esac

# null is accepted only when a raw pointer type supplies its context.
cat > build/null-pointer.yl <<'EOF'
fn int main() {
    let mut pointer: *int = null;
    if (pointer == null) {
        print("null");
    }
    let value: int = 42;
    pointer = ptr.address_of(value);
    if (pointer != null) {
        print("valid");
    }
    pointer = null;
    if (pointer == null) {
        print("cleared");
    }
    return 0;
}
EOF
./build/ylang check build/null-pointer.yl >/dev/null
./build/ylang build build/null-pointer.yl -o build/null-pointer >/dev/null
[ "$(./build/null-pointer)" = "$(printf 'null\nvalid\ncleared')" ]

cat > build/null-non-pointer.yl <<'EOF'
fn int main() {
    let value: int = null;
    return value;
}
EOF
if ./build/ylang check build/null-non-pointer.yl > build/null-non-pointer.out 2>&1; then
    echo "FAIL: null was accepted for a non-pointer type" >&2
    exit 1
fi
grep -Fq "Variable initializer type mismatch" build/null-non-pointer.out

cat > build/null-pointer-deref.yl <<'EOF'
fn int main() {
    let pointer: *int = null;
    unsafe {
        print(ptr.deref(pointer));
    }
    return 0;
}
EOF
./build/ylang build build/null-pointer-deref.yl -o build/null-pointer-deref >/dev/null
if ./build/null-pointer-deref > build/null-pointer-deref.out 2>&1; then
    echo "FAIL: dereferencing null did not trap" >&2
    exit 1
fi
grep -Fq "YLang runtime error: null pointer dereference" build/null-pointer-deref.out

# Raw pointers cross function parameters/returns; mutable pointers coerce to immutable only.
cat > build/raw-pointer-functions.yl <<'EOF'
fn int read_pointer(pointer: *int) {
    let mut result: int = 0;
    unsafe {
        result = ptr.deref(pointer);
    }
    return result;
}
fn *int identity_pointer(pointer: *int) {
    return pointer;
}
fn *int expose_readonly(pointer: *mut int) {
    return pointer;
}
fn *int empty_pointer() {
    return null;
}
fn bool is_null_pointer(pointer: *int) {
    return pointer == null;
}
fn int main() {
    if (is_null_pointer(null)) {
        print("null argument");
    }
    let empty: *int = empty_pointer();
    if (is_null_pointer(empty)) {
        print("null return");
    }
    let mut value: int = 41;
    let mutable_pointer: *mut int = ptr.address_of_mut(value);
    let immutable_pointer: *int = mutable_pointer;
    let forwarded: *int = identity_pointer(immutable_pointer);
    let returned_readonly: *int = expose_readonly(mutable_pointer);
    if (mutable_pointer == forwarded && mutable_pointer == returned_readonly) {
        print(read_pointer(mutable_pointer));
    }
    if (mutable_pointer != null) {
        print("non-null comparison");
    }
    return 0;
}
EOF
./build/ylang check build/raw-pointer-functions.yl >/dev/null
./build/ylang build build/raw-pointer-functions.yl -o build/raw-pointer-functions >/dev/null
[ "$(./build/raw-pointer-functions)" = "$(printf 'null argument\nnull return\n41\nnon-null comparison')" ]

cat > build/raw-pointer-mutability-reject.yl <<'EOF'
fn void requires_mut(pointer: *mut int) {
}
fn int main() {
    let value: int = 41;
    let pointer: *int = ptr.address_of(value);
    requires_mut(pointer);
    return 0;
}
EOF
if ./build/ylang check build/raw-pointer-mutability-reject.yl > build/raw-pointer-mutability-reject.out 2>&1; then
    echo "FAIL: immutable pointer was accepted as mutable" >&2
    exit 1
fi
grep -Fq "Function argument type mismatch" build/raw-pointer-mutability-reject.out

cat > build/null-pointer-write.yl <<'EOF'
fn int main() {
    let pointer: *mut int = null;
    unsafe {
        ptr.write(pointer, 9);
    }
    return 0;
}
EOF
./build/ylang build build/null-pointer-write.yl -o build/null-pointer-write >/dev/null
if ./build/null-pointer-write > build/null-pointer-write.out 2>&1; then
    echo "FAIL: writing through null did not trap" >&2
    exit 1
fi
grep -Fq "YLang runtime error: null pointer write" build/null-pointer-write.out

cat > build/null-pointer-offset.yl <<'EOF'
fn int main() {
    let pointer: *int = null;
    unsafe {
        print(ptr.deref(ptr.offset(pointer, 0)));
    }
    return 0;
}
EOF
./build/ylang build build/null-pointer-offset.yl -o build/null-pointer-offset >/dev/null
if ./build/null-pointer-offset > build/null-pointer-offset.out 2>&1; then
    echo "FAIL: offsetting null did not trap" >&2
    exit 1
fi
grep -Fq "YLang runtime error: null pointer arithmetic" build/null-pointer-offset.out

# Raw int pointers and unsafe blocks: positive C emission/deref/write and negative boundary checks.
cat > build/raw-pointer.yl <<'EOF'
function main() -> int {
    mut value: int = 41;
    let mut_ptr: *mut int = ptr.address_of_mut(value);
    unsafe {
        ptr.write(mut_ptr, 42);
    }
    unsafe {
        print(ptr.deref(mut_ptr));
        let offset_ptr: *mut int = ptr.offset(mut_ptr, 0);
        print(ptr.deref(offset_ptr));
    }
    print(value);
    return 0;
}
EOF
./build/ylang check build/raw-pointer.yl >/dev/null
./build/ylang build build/raw-pointer.yl -o build/raw-pointer >/dev/null
./build/raw-pointer > build/raw-pointer.out
printf '42\n42\n42\n' > build/raw-pointer.expected
diff -u build/raw-pointer.expected build/raw-pointer.out

cat > build/raw-pointer-no-unsafe.yl <<'EOF'
function main() -> int {
    mut value: int = 41;
    let ptr_value: *mut int = ptr.address_of_mut(value);
    print(ptr.deref(ptr_value));
    return 0;
}
EOF
if ./build/ylang check build/raw-pointer-no-unsafe.yl > build/raw-pointer-no-unsafe.out 2>&1; then
    echo "FAIL: raw pointer dereference outside unsafe was accepted" >&2
    exit 1
fi
grep -Fq "E2167" build/raw-pointer-no-unsafe.out

cat > build/raw-pointer-offset-no-unsafe.yl <<'EOF'
function main() -> int {
    let value: int = 41;
    let ptr_value: *int = ptr.address_of(value);
    let offset_ptr: *int = ptr.offset(ptr_value, 0);
    return 0;
}
EOF
if ./build/ylang check build/raw-pointer-offset-no-unsafe.yl > build/raw-pointer-offset-no-unsafe.out 2>&1; then
    echo "FAIL: raw pointer offset outside unsafe was accepted" >&2
    exit 1
fi
grep -Fq "E2170" build/raw-pointer-offset-no-unsafe.out

# General raw pointers: fixed-width scalar, enum, struct, tuple, nested pointer and fields.
cat > build/general-raw-pointers.yl <<'EOF'
enum Direction { North, East, South, West }
struct Point {
    int x;
    int y;
}
fn *Point point_identity(pointer: *Point) {
    return pointer;
}
fn int main() {
    mut small: i32 = 12;
    let small_ptr: *mut i32 = ptr.address_of_mut(small);
    unsafe {
        ptr.write(small_ptr, i32(22));
        let offset_ptr: *mut i32 = ptr.offset(small_ptr, 0);
        print(ptr.deref(offset_ptr));
    }

    mut direction: Direction = Direction.North;
    let direction_ptr: *mut Direction = ptr.address_of_mut(direction);
    unsafe {
        ptr.write(direction_ptr, Direction.East);
        if (ptr.deref(direction_ptr) == Direction.East) {
            print("enum-ok");
        }
    }

    mut point: Point = Point(3, 4);
    let point_ptr: *Point = point_identity(ptr.address_of(point));
    let field_ptr: *mut int = ptr.address_of_mut(point.x);
    unsafe {
        let point_copy: Point = ptr.deref(point_ptr);
        print(point_copy.x, point_copy.y);
        ptr.write(field_ptr, 8);
    }
    print(point.x);

    mut pair: (int, int) = (5, 9);
    let pair_ptr: *mut (int, int) = ptr.address_of_mut(pair);
    unsafe {
        ptr.write(pair_ptr, (7, 11));
        let pair_copy: (int, int) = ptr.deref(pair_ptr);
        print(pair_copy.0, pair_copy.1);
    }

    mut integer: int = 31;
    let inner: *mut int = ptr.address_of_mut(integer);
    let outer: **mut int = ptr.address_of(inner);
    mut nested_ok: bool = false;
    unsafe {
        nested_ok = ptr.deref(outer) == inner;
    }
    print(nested_ok);

    let null_point: *Point = null;
    if (null_point == null) {
        print("typed-null-ok");
    }

    mut label: string = "before";
    let label_ptr: *mut string = ptr.address_of_mut(label);
    unsafe {
        ptr.write(label_ptr, "after");
    }
    print(label);
    return 0;
}
EOF
./build/ylang check build/general-raw-pointers.yl >/dev/null
./build/ylang build build/general-raw-pointers.yl -o build/general-raw-pointers >/dev/null
cat > build/general-raw-pointers.expected <<'EOF'
22
enum-ok
3 4
8
7 11
true
typed-null-ok
after
EOF
./build/general-raw-pointers > build/general-raw-pointers.out
diff -u build/general-raw-pointers.expected build/general-raw-pointers.out

cat > build/raw-pointer-owned-target-reject.yl <<'EOF'
fn void invalid_pointer(value: *owned_string) {
}
fn int main() { return 0; }
EOF
if ./build/ylang check build/raw-pointer-owned-target-reject.yl > build/raw-pointer-owned-target-reject.out 2>&1; then
    echo "FAIL: raw pointer accepted owned_string storage" >&2
    exit 1
fi
grep -Fq "E2163" build/raw-pointer-owned-target-reject.out

# A struct that contains owned storage is not a valid raw-pointer target either.
cat > build/raw-pointer-owned-struct-reject.yl <<'EOF'
struct OwnedBox {
    owned_string value;
}
fn void invalid_box(value: *OwnedBox) {
}
fn int main() { return 0; }
EOF
if ./build/ylang check build/raw-pointer-owned-struct-reject.yl > build/raw-pointer-owned-struct-reject.out 2>&1; then
    echo "FAIL: raw pointer accepted a struct containing owned storage" >&2
    exit 1
fi
grep -Fq "E2163" build/raw-pointer-owned-struct-reject.out

# Dynamic arrays own their storage and cannot be exposed as raw-pointer targets.
cat > build/raw-pointer-owned-array-reject.yl <<'EOF'
fn void invalid_array(value: *Array<int>) {
}
fn int main() { return 0; }
EOF
if ./build/ylang check build/raw-pointer-owned-array-reject.yl > build/raw-pointer-owned-array-reject.out 2>&1; then
    echo "FAIL: raw pointer accepted an owning dynamic array" >&2
    exit 1
fi
grep -Fq "E2163" build/raw-pointer-owned-array-reject.out

# Self-referential pointer fields are revalidated after all struct fields are known.
cat > build/raw-pointer-self-owned-struct-reject.yl <<'EOF'
struct OwnedNode {
    *OwnedNode next;
    owned_string value;
}
fn int main() { return 0; }
EOF
if ./build/ylang check build/raw-pointer-self-owned-struct-reject.yl > build/raw-pointer-self-owned-struct-reject.out 2>&1; then
    echo "FAIL: self-pointer bypassed the owning-field target restriction" >&2
    exit 1
fi
grep -Fq "E2163" build/raw-pointer-self-owned-struct-reject.out

# A self-referential non-owning node remains valid and usable.
cat > build/raw-pointer-self-struct.yl <<'EOF'
struct Node {
    *Node next;
    int value;
}
fn int main() {
    let empty_next: *Node = null;
    mut first: Node = Node(empty_next, 11);
    mut second: Node = Node(empty_next, 22);
    let next_slot: *mut *Node = ptr.address_of_mut(first.next);
    let second_pointer: *Node = ptr.address_of(second);
    unsafe {
        ptr.write(next_slot, second_pointer);
        let linked_pointer: *Node = first.next;
        let linked_node: Node = ptr.deref(linked_pointer);
        print(linked_node.value);
    }
    return 0;
}
EOF
./build/ylang check build/raw-pointer-self-struct.yl >/dev/null
./build/ylang build build/raw-pointer-self-struct.yl -o build/raw-pointer-self-struct >/dev/null
[ "$(./build/raw-pointer-self-struct)" = "22" ]

# Address creation rejects temporaries rather than returning dangling pointers.
cat > build/raw-pointer-temporary-address-reject.yl <<'EOF'
fn int make_value() {
    return 7;
}
fn int main() {
    let pointer: *int = ptr.address_of(make_value());
    return 0;
}
EOF
if ./build/ylang check build/raw-pointer-temporary-address-reject.yl > build/raw-pointer-temporary-address-reject.out 2>&1; then
    echo "FAIL: raw pointer accepted the address of a temporary" >&2
    exit 1
fi
grep -Fq "E2164" build/raw-pointer-temporary-address-reject.out

cat > build/raw-pointer-mismatched-pointee.yl <<'EOF'
fn int main() {
    mut small: i32 = 4;
    let pointer: *mut i32 = ptr.address_of_mut(small);
    let incompatible: *int = pointer;
    return 0;
}
EOF
if ./build/ylang check build/raw-pointer-mismatched-pointee.yl > build/raw-pointer-mismatched-pointee.out 2>&1; then
    echo "FAIL: raw pointer conversion accepted different pointee types" >&2
    exit 1
fi
grep -Fq "Variable initializer type mismatch" build/raw-pointer-mismatched-pointee.out

cat > build/raw-pointer-write-mismatched-value.yl <<'EOF'
fn int main() {
    mut small: i32 = 4;
    let pointer: *mut i32 = ptr.address_of_mut(small);
    unsafe {
        ptr.write(pointer, 4);
    }
    return 0;
}
EOF
if ./build/ylang check build/raw-pointer-write-mismatched-value.yl > build/raw-pointer-write-mismatched-value.out 2>&1; then
    echo "FAIL: ptr.write accepted a value with a different pointee type" >&2
    exit 1
fi
grep -Fq "ptr.write value type must exactly match the pointer's pointee type." build/raw-pointer-write-mismatched-value.out

# Raw pointer intrinsic arguments retain YLang's left-to-right evaluation order.
cat > build/raw-pointer-argument-order.yl <<'EOF'
fn *mut int pointer_identity(pointer: *mut int) {
    print("pointer");
    return pointer;
}
fn int next_value() {
    print("value");
    return 99;
}
fn int next_offset() {
    print("offset");
    return 0;
}
fn int main() {
    mut value: int = 1;
    let pointer: *mut int = ptr.address_of_mut(value);
    unsafe {
        ptr.write(pointer_identity(pointer), next_value());
        let offset_pointer: *mut int = ptr.offset(pointer_identity(pointer), next_offset());
        print(ptr.deref(offset_pointer));
    }
    return 0;
}
EOF
./build/ylang check build/raw-pointer-argument-order.yl >/dev/null
./build/ylang build build/raw-pointer-argument-order.yl -o build/raw-pointer-argument-order >/dev/null
cat > build/raw-pointer-argument-order.expected <<'EOF'
pointer
value
pointer
offset
99
EOF
./build/raw-pointer-argument-order > build/raw-pointer-argument-order.out
diff -u build/raw-pointer-argument-order.expected build/raw-pointer-argument-order.out

# Mutable pointers may be viewed as immutable, but never the reverse.
cat > build/raw-pointer-mutability-conversion.yl <<'EOF'
fn int main() {
    mut value: int = 17;
    let writable: *mut int = ptr.address_of_mut(value);
    let readable: *int = writable;
    unsafe {
        if (ptr.deref(readable) != 17) { return 1; }
        ptr.write(writable, 18);
        if (ptr.deref(readable) != 18) { return 2; }
    }
    return 0;
}
EOF
./build/ylang check build/raw-pointer-mutability-conversion.yl >/dev/null
./build/ylang build build/raw-pointer-mutability-conversion.yl -o build/raw-pointer-mutability-conversion >/dev/null
./build/raw-pointer-mutability-conversion

cat > build/raw-pointer-write-readonly-reject.yl <<'EOF'
fn int main() {
    let value: int = 7;
    let pointer: *int = ptr.address_of(value);
    unsafe {
        ptr.write(pointer, 8);
    }
    return 0;
}
EOF
if ./build/ylang check build/raw-pointer-write-readonly-reject.yl > build/raw-pointer-write-readonly-reject.out 2>&1; then
    echo "FAIL: ptr.write accepted an immutable raw pointer" >&2
    exit 1
fi
grep -Fq "ptr.write requires a mutable raw pointer." build/raw-pointer-write-readonly-reject.out

cat > build/raw-pointer-address-immutable-reject.yl <<'EOF'
fn int main() {
    let value: int = 7;
    let pointer: *mut int = ptr.address_of_mut(value);
    return 0;
}
EOF
if ./build/ylang check build/raw-pointer-address-immutable-reject.yl > build/raw-pointer-address-immutable-reject.out 2>&1; then
    echo "FAIL: ptr.address_of_mut accepted an immutable source" >&2
    exit 1
fi
grep -Fq "E2165" build/raw-pointer-address-immutable-reject.out

# Each typed pointer helper traps null before dereference, write, or arithmetic.
cat > build/raw-pointer-null-deref.yl <<'EOF'
fn int main() {
    let pointer: *mut i32 = null;
    unsafe { print(ptr.deref(pointer)); }
    return 0;
}
EOF
./build/ylang build build/raw-pointer-null-deref.yl -o build/raw-pointer-null-deref >/dev/null
if ./build/raw-pointer-null-deref > build/raw-pointer-null-deref.out 2>&1; then
    echo "FAIL: null raw pointer dereference did not trap" >&2
    exit 1
else
    status=$?
    test "$status" -eq 70
fi
grep -Fq "null pointer dereference" build/raw-pointer-null-deref.out

cat > build/raw-pointer-null-write.yl <<'EOF'
fn int main() {
    let pointer: *mut i32 = null;
    unsafe { ptr.write(pointer, i32(1)); }
    return 0;
}
EOF
./build/ylang build build/raw-pointer-null-write.yl -o build/raw-pointer-null-write >/dev/null
if ./build/raw-pointer-null-write > build/raw-pointer-null-write.out 2>&1; then
    echo "FAIL: null raw pointer write did not trap" >&2
    exit 1
else
    status=$?
    test "$status" -eq 70
fi
grep -Fq "null pointer write" build/raw-pointer-null-write.out

cat > build/raw-pointer-null-offset.yl <<'EOF'
fn int main() {
    let pointer: *i32 = null;
    unsafe {
        let offset_pointer: *i32 = ptr.offset(pointer, 0);
    }
    return 0;
}
EOF
./build/ylang build build/raw-pointer-null-offset.yl -o build/raw-pointer-null-offset >/dev/null
if ./build/raw-pointer-null-offset > build/raw-pointer-null-offset.out 2>&1; then
    echo "FAIL: null raw pointer arithmetic did not trap" >&2
    exit 1
else
    status=$?
    test "$status" -eq 70
fi
grep -Fq "null pointer arithmetic" build/raw-pointer-null-offset.out

# Nested mutable pointers, whole-struct writes, and pointer equality inside tuples.
cat > build/raw-pointer-nested-and-aggregate.yl <<'EOF'
struct Point {
    int x;
    int y;
}
fn int main() {
    mut point: Point = Point(1, 2);
    let point_pointer: *mut Point = ptr.address_of_mut(point);
    unsafe {
        ptr.write(point_pointer, Point(9, 10));
        let copied: Point = ptr.deref(point_pointer);
        print(copied.x, copied.y);
    }

    mut value: int = 41;
    mut inner: *mut int = ptr.address_of_mut(value);
    let original_inner: *mut int = inner;
    let outer: *mut *mut int = ptr.address_of_mut(inner);
    unsafe {
        ptr.write(outer, null);
        if (ptr.deref(outer) == null) {
            print("nested-null-ok");
        }
        ptr.write(outer, original_inner);
        print(ptr.deref(ptr.deref(outer)));
    }

    let first: (*int, int) = (ptr.address_of(value), 1);
    let second: (*int, int) = (ptr.address_of(value), 1);
    if (first == second) {
        print("tuple-pointer-equality-ok");
    }

    let typed_null: *int = null;
    let null_pair: (*int, int) = (typed_null, 1);
    let null_pair_copy: (*int, int) = (typed_null, 1);
    if (null_pair == null_pair_copy) {
        print("typed-null-tuple-ok");
    }
    return 0;
}
EOF
./build/ylang check build/raw-pointer-nested-and-aggregate.yl >/dev/null
./build/ylang build build/raw-pointer-nested-and-aggregate.yl -o build/raw-pointer-nested-and-aggregate >/dev/null
cat > build/raw-pointer-nested-and-aggregate.expected <<'EOF'
9 10
nested-null-ok
41
tuple-pointer-equality-ok
typed-null-tuple-ok
EOF
./build/raw-pointer-nested-and-aggregate > build/raw-pointer-nested-and-aggregate.out
diff -u build/raw-pointer-nested-and-aggregate.expected build/raw-pointer-nested-and-aggregate.out

# Taking addresses of direct and nested tuple elements must preserve the exact place.
cat > build/raw-pointer-tuple-field-address.yl <<'EOF'
fn int main() {
    mut pair: (int, int) = (1, 2);
    mut nested: ((int, bool), int) = ((3, true), 4);
    let pair_second: *mut int = ptr.address_of_mut(pair.1);
    let nested_first: *mut int = ptr.address_of_mut(nested.0.0);
    unsafe {
        ptr.write(pair_second, 20);
        ptr.write(nested_first, 30);
        print(ptr.deref(pair_second));
        print(ptr.deref(nested_first));
    }
    print(pair.0, pair.1, nested.0.0, nested.1);
    return 0;
}
EOF
./build/ylang check build/raw-pointer-tuple-field-address.yl >/dev/null
./build/ylang build build/raw-pointer-tuple-field-address.yl -o build/raw-pointer-tuple-field-address >/dev/null
cat > build/raw-pointer-tuple-field-address.expected <<'EOF'
20
30
1 20 30 4
EOF
./build/raw-pointer-tuple-field-address > build/raw-pointer-tuple-field-address.out
diff -u build/raw-pointer-tuple-field-address.expected build/raw-pointer-tuple-field-address.out

# Typed nested pointers preserve pointee constness at every C typedef level.
cat > build/raw-pointer-nested-qualification.yl <<'EOF'
fn int main() {
    mut value: int = 10;
    mut slot: *int = ptr.address_of(value);
    let slot_pointer: *mut *int = ptr.address_of_mut(slot);
    unsafe {
        let recovered: *int = ptr.deref(slot_pointer);
        print(recovered == slot);
        print(ptr.deref(recovered));
    }
    return 0;
}
EOF
./build/ylang check build/raw-pointer-nested-qualification.yl >/dev/null
./build/ylang build build/raw-pointer-nested-qualification.yl -o build/raw-pointer-nested-qualification >/dev/null
cat > build/raw-pointer-nested-qualification.expected <<'EOF'
true
10
EOF
./build/raw-pointer-nested-qualification > build/raw-pointer-nested-qualification.out
diff -u build/raw-pointer-nested-qualification.expected build/raw-pointer-nested-qualification.out

# Nonzero pointer arithmetic may reach one-past an object and return within it.
cat > build/raw-pointer-offset-roundtrip.yl <<'EOF'
struct PointerOffsetCell {
    int value;
}
fn int main() {
    let mut cell: PointerOffsetCell = PointerOffsetCell(73);
    let pointer: *mut PointerOffsetCell = ptr.address_of_mut(cell);
    unsafe {
        let one_past: *mut PointerOffsetCell = ptr.offset(pointer, 1);
        let back: *mut PointerOffsetCell = ptr.offset(one_past, -1);
        print(ptr.deref(back).value);
    }
    return 0;
}
EOF
./build/ylang check build/raw-pointer-offset-roundtrip.yl >/dev/null
./build/ylang build build/raw-pointer-offset-roundtrip.yl -o build/raw-pointer-offset-roundtrip >/dev/null
printf '73\n' > build/raw-pointer-offset-roundtrip.expected
./build/raw-pointer-offset-roundtrip > build/raw-pointer-offset-roundtrip.out
diff -u build/raw-pointer-offset-roundtrip.expected build/raw-pointer-offset-roundtrip.out

# Shared and exclusive reference types are parsed and emitted as C pointer aliases.
cat > build/reference-type-signatures.yl <<'EOF'
fn int inspect(value: &int) {
    return 7;
}
fn int update(value: &mut int) {
    return 8;
}
fn int main() {
    return 0;
}
EOF
./build/ylang check build/reference-type-signatures.yl >/dev/null
./build/ylang build build/reference-type-signatures.yl -o build/reference-type-signatures >/dev/null
./build/reference-type-signatures

# References to void and null are rejected at the type boundary.
cat > build/invalid-void-reference.yl <<'EOF'
fn int invalid(value: &void) {
    return 0;
}
fn int main() {
    return 0;
}
EOF
if ./build/ylang check build/invalid-void-reference.yl > build/invalid-void-reference.out 2>&1; then
    echo "FAIL: a reference to void was accepted" >&2
    exit 1
fi
grep -Fq "A reference must point to a concrete value type." build/invalid-void-reference.out

# Lexical shared borrows may coexist and can be read through safe dereference.
cat > build/shared-borrows.yl <<'EOF'
fn int main() {
    let mut value: int = 10;
    let first: &int = &value;
    let second: &int = &value;
    print(*first, *second, value);
    return 0;
}
EOF
./build/ylang build build/shared-borrows.yl -o build/shared-borrows >/dev/null
[ "$(./build/shared-borrows)" = "10 10 10" ]

# An exclusive mutable borrow can be written through, but not accessed through its owner.
cat > build/mutable-borrow.yl <<'EOF'
fn int main() {
    let mut value: int = 10;
    let reference: &mut int = &mut value;
    *reference = 42;
    print(*reference);
    return 0;
}
EOF
./build/ylang build build/mutable-borrow.yl -o build/mutable-borrow >/dev/null
[ "$(./build/mutable-borrow)" = "42" ]

# A mutable borrow cannot be created from an immutable binding.
cat > build/immutable-mut-borrow.yl <<'EOF'
fn int main() {
    let value: int = 10;
    let reference: &mut int = &mut value;
    print(*reference);
    return 0;
}
EOF
if ./build/ylang check build/immutable-mut-borrow.yl > build/immutable-mut-borrow.out 2>&1; then
    echo "FAIL: mutable borrow of immutable binding was accepted" >&2
    exit 1
fi
grep -Fq "Cannot mutably borrow an immutable binding." build/immutable-mut-borrow.out

# A live shared borrow prevents mutation of its owner.
cat > build/assign-while-shared-borrowed.yl <<'EOF'
fn int main() {
    let mut value: int = 10;
    let reference: &int = &value;
    value = 11;
    print(*reference);
    return 0;
}
EOF
if ./build/ylang check build/assign-while-shared-borrowed.yl > build/assign-while-shared-borrowed.out 2>&1; then
    echo "FAIL: owner assignment during a shared borrow was accepted" >&2
    exit 1
fi
grep -Fq "Cannot assign to a value while it is borrowed." build/assign-while-shared-borrowed.out

# A live mutable borrow prevents reading the owner directly.
cat > build/read-while-mutably-borrowed.yl <<'EOF'
fn int main() {
    let mut value: int = 10;
    let reference: &mut int = &mut value;
    print(value);
    print(*reference);
    return 0;
}
EOF
if ./build/ylang check build/read-while-mutably-borrowed.yl > build/read-while-mutably-borrowed.out 2>&1; then
    echo "FAIL: direct owner access during mutable borrow was accepted" >&2
    exit 1
fi
grep -Fq "Cannot access an owner while it is mutably borrowed." build/read-while-mutably-borrowed.out

# A mutable borrow conflicts with an existing shared borrow.
cat > build/shared-mut-borrow-conflict.yl <<'EOF'
fn int main() {
    let mut value: int = 10;
    let shared: &int = &value;
    let exclusive: &mut int = &mut value;
    print(*shared, *exclusive);
    return 0;
}
EOF
if ./build/ylang check build/shared-mut-borrow-conflict.yl > build/shared-mut-borrow-conflict.out 2>&1; then
    echo "FAIL: shared and mutable borrows of the same owner were accepted" >&2
    exit 1
fi
grep -Fq "Mutable borrow conflicts with an existing borrow." build/shared-mut-borrow-conflict.out

# Safe references can cross ordinary YLang function-call boundaries.
cat > build/reference-parameters.yl <<'EOF'
fn int inspect(value: &int) {
    return *value;
}
fn int increment(value: &mut int) {
    *value = *value + 1;
    return *value;
}
fn int main() {
    let mut number: int = 40;
    {
        let reader: &int = &number;
        print(inspect(reader));
    }
    let writer: &mut int = &mut number;
    print(inspect(writer));
    print(increment(writer));
    return 0;
}
EOF
./build/ylang build build/reference-parameters.yl -o build/reference-parameters >/dev/null
[ "$(./build/reference-parameters)" = "40
40
41" ]

# Single-statement match arms each have their own lexical scope.
# Reusing the same binding name in both arms is valid, and their borrows end
# before the statement following match.
cat > build/match-arm-borrow-scope.yl <<'EOF'
enum BorrowChoice { First, Second }
fn int main() {
    let mut int value = 10;
    let BorrowChoice choice = BorrowChoice.First;
    match (choice) {
        BorrowChoice.First -> let reference: &int = &value;
        BorrowChoice.Second -> let reference: &int = &value;
    }
    value = 11;
    print(value);
    return 0;
}
EOF
./build/ylang build build/match-arm-borrow-scope.yl -o build/match-arm-borrow-scope >/dev/null
[ "$(./build/match-arm-borrow-scope)" = "11" ]

# A nested lexical scope releases its borrow, allowing the owner to be used again.
cat > build/borrow-scope-release.yl <<'EOF'
fn int main() {
    let mut number: int = 10;
    {
        let reference: &mut int = &mut number;
        *reference = 11;
    }
    number = 12;
    print(number);
    return 0;
}
EOF
./build/ylang build build/borrow-scope-release.yl -o build/borrow-scope-release >/dev/null
[ "$(./build/borrow-scope-release)" = "12" ]

 
# References to array indices, tuple elements, and struct fields preserve the tracked place.
cat > build/borrow-indexed-and-composite-places.yl <<'EOF'
struct BorrowPoint {
    int x;
    int y;
}
fn int main() {
    let mut int values[] = [1, 2, 3];
    let mut pair: (int, int) = (4, 5);
    let mut BorrowPoint point = BorrowPoint(6, 7);
    {
        let element: &mut int = &mut values[1];
        let tuple_value: &mut int = &mut pair.0;
        let field_value: &mut int = &mut point.x;
        *element = 20;
        *tuple_value = 40;
        *field_value = 60;
    }
    print(values[0], values[1], values[2]);
    print(pair.0, pair.1, point.x, point.y);
    return 0;
}
EOF
./build/ylang build build/borrow-indexed-and-composite-places.yl -o build/borrow-indexed-and-composite-places >/dev/null
[ "$(./build/borrow-indexed-and-composite-places)" = "1 20 3
40 5 60 7" ]

# Shared references may read owning array elements without transferring ownership.
cat > build/borrow-owned-array-element-shared.yl <<'EOF'
fn int main() {
    let owned_string values[] = [string.own("alpha")];
    let reference: &owned_string = &values[0];
    print(*reference);
    return 0;
}
EOF
./build/ylang build build/borrow-owned-array-element-shared.yl -o build/borrow-owned-array-element-shared >/dev/null
[ "$(./build/borrow-owned-array-element-shared)" = "alpha" ]

# Mutable references to owning array elements remain rejected until element drop glue exists.
cat > build/borrow-owned-array-element-mutable-rejected.yl <<'EOF'
fn int main() {
    let mut owned_string values[] = [string.own("alpha")];
    let reference: &mut owned_string = &mut values[0];
    print(*reference);
    return 0;
}
EOF
if ./build/ylang check build/borrow-owned-array-element-mutable-rejected.yl > build/borrow-owned-array-element-mutable-rejected.out 2>&1; then
    echo "FAIL: mutable borrow of an owning array element was accepted" >&2
    exit 1
fi
grep -Fq "Mutable element borrows are not supported for owning arrays yet." build/borrow-owned-array-element-mutable-rejected.out

# Borrowing one indexed element conservatively locks the whole array owner.
cat > build/borrow-indexed-owner-mutation-rejected.yl <<'EOF'
fn int main() {
    let mut int values[] = [1, 2, 3];
    let reference: &int = &values[0];
    values[1] = 9;
    print(*reference);
    return 0;
}
EOF
if ./build/ylang check build/borrow-indexed-owner-mutation-rejected.yl > build/borrow-indexed-owner-mutation-rejected.out 2>&1; then
    echo "FAIL: mutating an array owner while an indexed element was borrowed was accepted" >&2
    exit 1
fi
grep -Fq "Cannot assign to a value while it is borrowed." build/borrow-indexed-owner-mutation-rejected.out

# Branch and loop bodies release local borrows before the following statement.
./build/ylang build tests/borrow-control-flow-scope.yl -o build/borrow-control-flow-scope >/dev/null
[ "$(./build/borrow-control-flow-scope)" = "10
13" ]

# Borrow bindings must be released on break, continue, and early return paths.
./build/ylang build tests/borrow-loop-exits.yl -o build/borrow-loop-exits >/dev/null
[ "$(./build/borrow-loop-exits)" = "10
13 20" ]

# Single-statement loop bodies have lexical scopes; body borrows end before
# the while exit path and before a for loop's increment expression.
./build/ylang build tests/borrow-loop-body-scope.yl -o build/borrow-loop-body-scope >/dev/null
[ "$(./build/borrow-loop-body-scope)" = "13" ]


# A borrow created in the for initializer is released when the for scope ends.
cat > build/for-initializer-borrow-release.yl <<'EOF'
fn int main() {
    let mut value: int = 10;
    for (let reference: &int = &value; false; ) {
        print(*reference);
    }
    value = 11;
    print(value);
    return 0;
}
EOF
./build/ylang build build/for-initializer-borrow-release.yl -o build/for-initializer-borrow-release >/dev/null
[ "$(./build/for-initializer-borrow-release)" = "11" ]

# Safe references cannot escape through a function return type.
cat > build/reference-return-rejected.yl <<'EOF'
fn &int invalid(value: &int) {
    return value;
}
fn int main() {
    return 0;
}
EOF
if ./build/ylang check build/reference-return-rejected.yl > build/reference-return-rejected.out 2>&1; then
    echo "FAIL: safe reference return was accepted" >&2
    exit 1
fi
grep -Fq "Functions cannot return safe references in this stage." build/reference-return-rejected.out

# A mutable reference cannot be duplicated across two parameters of one call.
cat > build/duplicate-mutable-reference-arguments.yl <<'EOF'
fn int update_both(first: &mut int, second: &mut int) {
    *first = 1;
    *second = 2;
    return 0;
}
fn int main() {
    let mut value: int = 0;
    let reference: &mut int = &mut value;
    update_both(reference, reference);
    return 0;
}
EOF
if ./build/ylang check build/duplicate-mutable-reference-arguments.yl > build/duplicate-mutable-reference-arguments.out 2>&1; then
    echo "FAIL: duplicate exclusive reference arguments were accepted" >&2
    exit 1
fi
grep -Fq "A function call cannot receive overlapping exclusive references." build/duplicate-mutable-reference-arguments.out

# Shared references are read-only even when their owner is mutable.
cat > build/write-through-shared-reference.yl <<'EOF'
fn int main() {
    let mut value: int = 10;
    let reference: &int = &value;
    *reference = 11;
    return 0;
}
EOF
if ./build/ylang check build/write-through-shared-reference.yl > build/write-through-shared-reference.out 2>&1; then
    echo "FAIL: write through a shared reference was accepted" >&2
    exit 1
fi
grep -Fq "Cannot write through a shared reference." build/write-through-shared-reference.out

# An exclusive reference can be reborrowed mutably for a child lexical scope.
cat > build/mutable-reference-reborrow.yl <<'EOF'
fn int main() {
    let mut value: int = 10;
    {
        let first: &mut int = &mut value;
        {
            let second: &mut int = first;
            *second = 11;
        }
        *first = 12;
    }
    print(value);
    return 0;
}
EOF
./build/ylang build build/mutable-reference-reborrow.yl -o build/mutable-reference-reborrow >/dev/null
[ "$(./build/mutable-reference-reborrow)" = "12" ]

# An exclusive reference may be reborrowed as shared, and shared children may coexist.
cat > build/shared-reborrow-from-mutable.yl <<'EOF'
fn int main() {
    let mut value: int = 10;
    {
        let writer: &mut int = &mut value;
        {
            let first: &int = writer;
            let second: &int = first;
            print(*first, *second);
        }
        *writer = 12;
    }
    print(value);
    return 0;
}
EOF
./build/ylang build build/shared-reborrow-from-mutable.yl -o build/shared-reborrow-from-mutable >/dev/null
[ "$(./build/shared-reborrow-from-mutable)" = "10 10
12" ]

# Function reference parameters may be locally reborrowed and restored.
cat > build/reborrow-reference-parameter.yl <<'EOF'
fn int reborrow_parameter(writer: &mut int) {
    {
        let reader: &int = writer;
        print(*reader);
    }
    {
        let nested: &mut int = writer;
        *nested = 21;
    }
    *writer = 22;
    return 0;
}

fn int main() {
    let mut int value = 20;
    reborrow_parameter(&mut value);
    print(value);
    return 0;
}
EOF
./build/ylang build build/reborrow-reference-parameter.yl -o build/reborrow-reference-parameter >/dev/null
[ "$(./build/reborrow-reference-parameter)" = "20
22" ]

# The original mutable reference is unavailable while its shared reborrow lives.
cat > build/use-mutable-during-shared-reborrow.yl <<'EOF'
fn int main() {
    let mut value: int = 10;
    let writer: &mut int = &mut value;
    {
        let reader: &int = writer;
        *writer = 11;
        print(*reader);
    }
    return 0;
}
EOF
if ./build/ylang check build/use-mutable-during-shared-reborrow.yl > build/use-mutable-during-shared-reborrow.out 2>&1; then
    echo "FAIL: mutable reference use during a shared reborrow was accepted" >&2
    exit 1
fi
grep -Fq "Cannot use a mutable reference while it is reborrowed as shared." build/use-mutable-during-shared-reborrow.out

# A shared reference cannot be reborrowed mutably.
cat > build/mutable-reborrow-from-shared.yl <<'EOF'
fn int main() {
    let mut value: int = 10;
    let reader: &int = &value;
    let writer: &mut int = reader;
    *writer = 11;
    return 0;
}
EOF
if ./build/ylang check build/mutable-reborrow-from-shared.yl > build/mutable-reborrow-from-shared.out 2>&1; then
    echo "FAIL: mutable reborrow from a shared reference was accepted" >&2
    exit 1
fi
grep -Fq "Variable initializer type mismatch." build/mutable-reborrow-from-shared.out

# Moving an owned resource is forbidden while a shared reference is live.
cat > build/move-while-borrowed.yl <<'EOF'
fn int main() {
    let first: owned_string = string.own("owned");
    let reference: &owned_string = &first;
    let second: owned_string = move(first);
    print(*reference, second);
    return 0;
}
EOF
if ./build/ylang check build/move-while-borrowed.yl > build/move-while-borrowed.out 2>&1; then
    echo "FAIL: move while borrowed was accepted" >&2
    exit 1
fi
grep -Fq "Cannot move a value while it is borrowed." build/move-while-borrowed.out

# Once the lexical borrow scope ends, ownership can be transferred normally.
cat > build/move-after-borrow-scope.yl <<'EOF'
fn int main() {
    let first: owned_string = string.own("owned");
    {
        let reference: &owned_string = &first;
        print(*reference);
    }
    let second: owned_string = move(first);
    print(second);
    return 0;
}
EOF
./build/ylang build build/move-after-borrow-scope.yl -o build/move-after-borrow-scope >/dev/null
[ "$(./build/move-after-borrow-scope)" = "owned
owned" ]

# Struct fields are borrowable places; the whole containing struct stays exclusively borrowed.
cat > build/borrow-struct-field.yl <<'EOF'
struct BorrowPoint {
    int x;
    int y;
}
fn int main() {
    let mut point: BorrowPoint = BorrowPoint(3, 4);
    {
        let x_reference: &mut int = &mut point.x;
        *x_reference = 9;
        print(*x_reference);
    }
    print(point.x, point.y);
    return 0;
}
EOF
./build/ylang build build/borrow-struct-field.yl -o build/borrow-struct-field >/dev/null
[ "$(./build/borrow-struct-field)" = "9
9 4" ]

# Dynamic array mutation and free cannot invalidate a live reference to its owner.
cat > build/array-mutate-while-borrowed.yl <<'EOF'
fn int main() {
    mut values: Array<int> = array.new(2);
    {
        let reference: &Array<int> = &values;
        array.push(values, 10);
    }
    return 0;
}
EOF
if ./build/ylang check build/array-mutate-while-borrowed.yl > build/array-mutate-while-borrowed.out 2>&1; then
    echo "FAIL: array mutation while borrowed was accepted" >&2
    exit 1
fi
grep -Fq "Cannot mutate or free an Array<int> while it is borrowed." build/array-mutate-while-borrowed.out

cat > build/array-free-while-borrowed.yl <<'EOF'
fn int main() {
    mut values: Array<int> = array.new(2);
    {
        let reference: &Array<int> = &values;
        array.free(values);
    }
    return 0;
}
EOF
if ./build/ylang check build/array-free-while-borrowed.yl > build/array-free-while-borrowed.out 2>&1; then
    echo "FAIL: array free while borrowed was accepted" >&2
    exit 1
fi
grep -Fq "Cannot mutate or free an Array<int> while it is borrowed." build/array-free-while-borrowed.out

# Array mutation becomes available again after the reference scope ends.
cat > build/array-mutate-after-borrow.yl <<'EOF'
fn int main() {
    mut values: Array<int> = array.new(2);
    {
        let reference: &Array<int> = &values;
    }
    array.push(values, 10);
    print(array.length(values), array.get(values, 0));
    return 0;
}
EOF
./build/ylang build build/array-mutate-after-borrow.yl -o build/array-mutate-after-borrow >/dev/null
[ "$(./build/array-mutate-after-borrow)" = "1 10" ]

# Read-only dynamic-array operations accept shared and mutable references.
cat > build/array-read-through-reference.yl <<'EOF'
fn int first(values: &Array<int>) {
    return array.get(values, 0);
}
fn int count(values: &Array<int>) {
    return array.length(values);
}
fn int first_mut(values: &mut Array<int>) {
    return array.get(values, 0);
}
fn int main() {
    mut values: Array<int> = array.new(2);
    array.resize(values, 2);
    array.set(values, 0, 41);
    array.set(values, 1, 42);
    print(first(&values), count(&values), first_mut(&mut values));
    print(array.get(values, 1));
    return 0;
}
EOF
./build/ylang check build/array-read-through-reference.yl >/dev/null
./build/ylang build build/array-read-through-reference.yl -o build/array-read-through-reference >/dev/null
[ "$(./build/array-read-through-reference)" = "$(printf '41 2 41\n42')" ]

# Read-only references do not grant permission to mutate or free the array.
cat > build/array-set-through-reference-rejected.yl <<'EOF'
fn void invalid(values: &Array<int>) {
    array.set(values, 0, 9);
}
fn int main() { return 0; }
EOF
if ./build/ylang check build/array-set-through-reference-rejected.yl > build/array-set-through-reference-rejected.out 2>&1; then
    echo "FAIL: array.set accepted a shared array reference" >&2
    exit 1
fi
grep -Fq "This array operation requires a named Array<int> owner." build/array-set-through-reference-rejected.out

cat > build/array-push-through-reference-rejected.yl <<'EOF'
fn void invalid(values: &mut Array<int>) {
    array.push(values, 9);
}
fn int main() { return 0; }
EOF
if ./build/ylang check build/array-push-through-reference-rejected.yl > build/array-push-through-reference-rejected.out 2>&1; then
    echo "FAIL: array.push accepted a mutable array reference" >&2
    exit 1
fi
grep -Fq "This array operation requires a named Array<int> owner." build/array-push-through-reference-rejected.out

cat > build/array-resize-through-reference-rejected.yl <<'EOF'
fn void invalid(values: &mut Array<int>) {
    array.resize(values, 4);
}
fn int main() { return 0; }
EOF
if ./build/ylang check build/array-resize-through-reference-rejected.yl > build/array-resize-through-reference-rejected.out 2>&1; then
    echo "FAIL: array.resize accepted a mutable array reference" >&2
    exit 1
fi
grep -Fq "This array operation requires a named Array<int> owner." build/array-resize-through-reference-rejected.out

cat > build/array-free-through-reference-rejected.yl <<'EOF'
fn void invalid(values: &Array<int>) {
    array.free(values);
}
fn int main() { return 0; }
EOF
if ./build/ylang check build/array-free-through-reference-rejected.yl > build/array-free-through-reference-rejected.out 2>&1; then
    echo "FAIL: array.free accepted a shared array reference" >&2
    exit 1
fi
grep -Fq "This array operation requires a named Array<int> owner." build/array-free-through-reference-rejected.out

# Direct call-site borrows are temporary and released as soon as the synchronous call returns.
cat > build/direct-call-borrows.yl <<'EOF'
fn int inspect(value: &int) {
    return *value;
}
fn int increment(value: &mut int) {
    *value = *value + 1;
    return *value;
}
fn int main() {
    let mut number: int = 40;
    print(inspect(&number));
    print(increment(&mut number));
    print(number);
    return 0;
}
EOF
./build/ylang build build/direct-call-borrows.yl -o build/direct-call-borrows >/dev/null
[ "$(./build/direct-call-borrows)" = "40
41
41" ]

# Multiple direct shared borrows of one owner are allowed in the same call.
cat > build/direct-shared-borrow-alias.yl <<'EOF'
fn int sum(first: &int, second: &int) {
    return *first + *second;
}
fn int main() {
    let value: int = 21;
    print(sum(&value, &value));
    return 0;
}
EOF
./build/ylang build build/direct-shared-borrow-alias.yl -o build/direct-shared-borrow-alias >/dev/null
[ "$(./build/direct-shared-borrow-alias)" = "42" ]

# Two direct exclusive borrows of the same owner in one call are rejected.
cat > build/direct-exclusive-borrow-alias.yl <<'EOF'
fn int update_both(first: &mut int, second: &mut int) {
    *first = 1;
    *second = 2;
    return 0;
}
fn int main() {
    let mut value: int = 0;
    update_both(&mut value, &mut value);
    return 0;
}
EOF
if ./build/ylang check build/direct-exclusive-borrow-alias.yl > build/direct-exclusive-borrow-alias.out 2>&1; then
    echo "FAIL: overlapping direct exclusive call borrows were accepted" >&2
    exit 1
fi
grep -Fq "Cannot access an owner while it is mutably borrowed." build/direct-exclusive-borrow-alias.out

# A direct mutable place borrow is downgraded when the callee only accepts shared access.
cat > build/direct-mutable-to-shared-call.yl <<'EOF'
fn int sum(first: &int, second: &int) {
    return *first + *second;
}
fn int main() {
    let mut value: int = 21;
    print(sum(&mut value, &value));
    print(value);
    return 0;
}
EOF
./build/ylang build build/direct-mutable-to-shared-call.yl -o build/direct-mutable-to-shared-call >/dev/null
[ "$(./build/direct-mutable-to-shared-call)" = "42
21" ]

# A mutable borrow expression does not become valid on an immutable owner just because the callee wants shared access.
cat > build/mut-borrow-immutable-shared-parameter.yl <<'EOF'
fn int inspect(value: &int) {
    return *value;
}
fn int main() {
    let value: int = 10;
    print(inspect(&mut value));
    return 0;
}
EOF
if ./build/ylang check build/mut-borrow-immutable-shared-parameter.yl > build/mut-borrow-immutable-shared-parameter.out 2>&1; then
    echo "FAIL: mutable borrow of immutable owner was downgraded and accepted" >&2
    exit 1
fi
grep -Fq "Cannot mutably borrow an immutable binding." build/mut-borrow-immutable-shared-parameter.out

# Copying a shared reference creates another tracked shared borrow.
cat > build/copy-shared-reference.yl <<'EOF'
fn int main() {
    let value: int = 17;
    let first: &int = &value;
    {
        let second: &int = first;
        print(*second);
    }
    let third: &int = &value;
    print(*first, *third);
    return 0;
}
EOF
./build/ylang build build/copy-shared-reference.yl -o build/copy-shared-reference >/dev/null
[ "$(./build/copy-shared-reference)" = "17
17 17" ]

# Safe references cannot be stored in global bindings.
cat > build/global-reference-rejected.yl <<'EOF'
let const &int global_reference = null;
fn int main() {
    return 0;
}
EOF
if ./build/ylang check build/global-reference-rejected.yl > build/global-reference-rejected.out 2>&1; then
    echo "FAIL: global safe reference was accepted" >&2
    exit 1
fi
grep -Fq "References cannot be stored in global bindings." build/global-reference-rejected.out

# Replacing an owned string through a mutable reference drops the old value first.
cat > build/replace-owned-through-reference.yl <<'EOF'
fn int main() {
    let mut value: owned_string = string.own("old");
    {
        let reference: &mut owned_string = &mut value;
        *reference = string.own("new");
        print(*reference);
    }
    return 0;
}
EOF
./build/ylang build build/replace-owned-through-reference.yl -o build/replace-owned-through-reference >/dev/null
YLANG_MEMORY_STATS=1 ./build/replace-owned-through-reference > build/replace-owned-through-reference.out 2> build/replace-owned-through-reference.err
printf 'new\n' > build/replace-owned-through-reference.expected
diff -u build/replace-owned-through-reference.expected build/replace-owned-through-reference.out
grep -Eq 'YLang memory stats: tracked_allocations=0 tracked_bytes=0' build/replace-owned-through-reference.err

# References cannot be hidden inside nested tuple types.
cat > build/nested-reference-storage-rejected.yl <<'EOF'
fn int invalid(value: ((int, &int), bool)) {
    return 0;
}
fn int main() {
    return 0;
}
EOF
if ./build/ylang check build/nested-reference-storage-rejected.yl > build/nested-reference-storage-rejected.out 2>&1; then
    echo "FAIL: nested reference inside tuple storage was accepted" >&2
    exit 1
fi
grep -Fq "This type cannot currently be stored in a tuple." build/nested-reference-storage-rejected.out

# Dereferencing a reference to owned storage produces a borrowed view, not a new owner.
cat > build/copy-owned-from-reference.yl <<'EOF'
fn int main() {
    let value: owned_string = string.own("owned");
    let reference: &owned_string = &value;
    let copy: owned_string = *reference;
    print(copy);
    return 0;
}
EOF
if ./build/ylang check build/copy-owned-from-reference.yl > build/copy-owned-from-reference.out 2>&1; then
    echo "FAIL: borrowed owned storage was copied into a new owner" >&2
    exit 1
fi
grep -Fq "Cannot initialize an owner from a borrowed reference value." build/copy-owned-from-reference.out

# A null element in an inferred tuple has no type context and must be rejected.
cat > build/tuple-null-without-context.yl <<'EOF'
fn int main() {
    let invalid: (*int, int) = (null, 1);
    return 0;
}
EOF
if ./build/ylang check build/tuple-null-without-context.yl > build/tuple-null-without-context.out 2>&1; then
    echo "FAIL: tuple literal inferred an untyped null element" >&2
    exit 1
fi
grep -Fq "A null literal needs an explicit raw-pointer type context" build/tuple-null-without-context.out

# Fixed-width integer types use exact C representations and reject implicit narrowing.
./build/ylang check tests/fixed-width.yl >/dev/null
./build/ylang build tests/fixed-width.yl -o build/test-fixed-width >/dev/null
./build/test-fixed-width > build/fixed-width.out
diff -u tests/expected-fixed-width.txt build/fixed-width.out

cat > build/fixed-width-conversions.yl <<'EOF'
function main() -> int {
    let max_unsigned: u64 = u64(18446744073709551615);
    let copied_unsigned: u64 = u64(max_unsigned);
    let max_signed: i64 = i64(u64(9223372036854775807));
    let max_u32: u32 = u32(u64(4294967295));
    let max_byte: byte = byte(u64(255));
    print(max_unsigned, copied_unsigned, max_signed, max_u32, max_byte);
    return 0;
}
EOF
./build/ylang check build/fixed-width-conversions.yl >/dev/null
./build/ylang build build/fixed-width-conversions.yl -o build/fixed-width-conversions >/dev/null
test "$(./build/fixed-width-conversions)" = "18446744073709551615 18446744073709551615 9223372036854775807 4294967295 255"

cat > build/fixed-width-conversion-overflow.yl <<'EOF'
function main() -> int {
    let too_large: u64 = 9223372036854775808;
    let invalid: i64 = i64(too_large);
    return 0;
}
EOF
./build/ylang build build/fixed-width-conversion-overflow.yl -o build/fixed-width-conversion-overflow >/dev/null
set +e
./build/fixed-width-conversion-overflow > build/fixed-width-conversion-overflow.out 2>&1
conversion_status=$?
set -e
test "$conversion_status" -eq 70
grep -Fq "fixed-width integer conversion out of range" build/fixed-width-conversion-overflow.out

cat > build/fixed-width-negative-to-unsigned.yl <<'EOF'
function main() -> int {
    let negative: i64 = -1;
    let invalid: u64 = u64(negative);
    return 0;
}
EOF
./build/ylang build build/fixed-width-negative-to-unsigned.yl -o build/fixed-width-negative-to-unsigned >/dev/null
set +e
./build/fixed-width-negative-to-unsigned > build/fixed-width-negative-to-unsigned.out 2>&1
negative_conversion_status=$?
set -e
test "$negative_conversion_status" -eq 70
grep -Fq "fixed-width integer conversion out of range" build/fixed-width-negative-to-unsigned.out

cat > build/fixed-width-u64-to-u32-overflow.yl <<'EOF'
function main() -> int {
    let too_large: u64 = u64(4294967296);
    let invalid: u32 = u32(too_large);
    return 0;
}
EOF
./build/ylang build build/fixed-width-u64-to-u32-overflow.yl -o build/fixed-width-u64-to-u32-overflow >/dev/null
set +e
./build/fixed-width-u64-to-u32-overflow > build/fixed-width-u64-to-u32-overflow.out 2>&1
u32_conversion_status=$?
set -e
test "$u32_conversion_status" -eq 70
grep -Fq "fixed-width integer conversion out of range" build/fixed-width-u64-to-u32-overflow.out

cat > build/fixed-width-u64-to-byte-overflow.yl <<'EOF'
function main() -> int {
    let too_large: u64 = u64(256);
    let invalid: byte = byte(too_large);
    return 0;
}
EOF
./build/ylang build build/fixed-width-u64-to-byte-overflow.yl -o build/fixed-width-u64-to-byte-overflow >/dev/null
set +e
./build/fixed-width-u64-to-byte-overflow > build/fixed-width-u64-to-byte-overflow.out 2>&1
byte_conversion_status=$?
set -e
test "$byte_conversion_status" -eq 70
grep -Fq "byte conversion is outside the range 0..255" build/fixed-width-u64-to-byte-overflow.out

cat > build/fixed-width-i8-overflow.yl <<'EOF'
function main() -> int {
    let mut value: i8 = 127;
    value = value + 1;
    return 0;
}
EOF
./build/ylang build build/fixed-width-i8-overflow.yl -o build/fixed-width-i8-overflow >/dev/null
set +e
./build/fixed-width-i8-overflow > build/fixed-width-i8-overflow.out 2>&1
fixed_status=$?
set -e
test "$fixed_status" -eq 70
grep -Fq "fixed-width integer overflow in addition" build/fixed-width-i8-overflow.out

cat > build/fixed-width-i8-negative.yl <<'EOF'
function main() -> int {
    let value: i8 = -129;
    return 0;
}
EOF
if ./build/ylang check build/fixed-width-i8-negative.yl > build/fixed-width-i8-negative.out 2>&1; then
    echo "FAIL: i8 accepted a value below -128" >&2
    exit 1
fi
grep -Fq "Fixed-width integer literal is out of range" build/fixed-width-i8-negative.out

cat > build/fixed-width-mixed-arithmetic.yl <<'EOF'
function main() -> int {
    let i32 value = 1;
    let u32 other = 2;
    print(value + other);
    return 0;
}
EOF
if ./build/ylang check build/fixed-width-mixed-arithmetic.yl > build/fixed-width-mixed-arithmetic.out 2>&1; then
    echo "FAIL: mixed signed and unsigned fixed-width arithmetic was accepted" >&2
    exit 1
fi
grep -Fq "Arithmetic operands must have the same numeric type" build/fixed-width-mixed-arithmetic.out

# String and character escapes must have the same byte semantics in generated C.
./build/ylang check tests/escape-parity.yl >/dev/null
./build/ylang build tests/escape-parity.yl -o build/test-escape-parity >/dev/null
./build/test-escape-parity > build/escape-parity.out
diff -u tests/expected-escape-parity.txt build/escape-parity.out

# C trigraph sequences must survive unchanged in plain strings and f-string text.
./build/ylang check tests/trigraph-parity.yl >/dev/null
./build/ylang emit-c tests/trigraph-parity.yl -o build/trigraph-parity-generated.c >/dev/null
grep -Fq '\?\?=' build/trigraph-parity-generated.c
./build/ylang build tests/trigraph-parity.yl -o build/test-trigraph-parity >/dev/null
./build/test-trigraph-parity > build/trigraph-parity.out
diff -u tests/expected-trigraph-parity.txt build/trigraph-parity.out

# F-strings use the same escape decoder and unknown-escape fallback.
cat > build/fstring-escape.yl <<'EOF'
function main() -> int {
    print(f"hex \x4142");
    print(f"unknown \q");
    print(f"brace \{x\}");
    return 0;
}
EOF
./build/ylang build build/fstring-escape.yl -o build/test-fstring-escape >/dev/null
./build/test-fstring-escape > build/fstring-escape.out
diff -u tests/expected-fstring-escapes.txt build/fstring-escape.out
if ./build/ylang check tests/invalid-to-int.yl > build/invalid-to-int.out 2>&1; then
    echo "FAIL: to_int accepted an int argument" >&2
    exit 1
fi
grep -q "to_int expects a float argument" build/invalid-to-int.out
./build/ylang emit-c examples/demo.yl -o build/demo-generated.c > build/emit-c.out
grep -Fq "Generated by YLang v${EXPECTED_VERSION}" build/demo-generated.c

bash -n tools/test-2.2-candidate.sh

# Debug metadata maps generated C statements back to their original YLang lines.
./build/ylang emit-c tests/debug-source-map.yl -o build/debug-source-map.c >/dev/null
grep -Fq '#line 2 "tests/debug-source-map.yl"' build/debug-source-map.c
grep -Fq '#line 4 "tests/debug-source-map.yl"' build/debug-source-map.c
./build/ylang build tests/debug-source-map.yl -o build/test-debug-source-map >/dev/null
[ "$(./build/test-debug-source-map)" = "42" ]

# Imported modules retain their original source path, including paths with spaces.
./build/ylang check tests/debug-source-map-import.yl >/dev/null
./build/ylang emit-c tests/debug-source-map-import.yl -o build/debug-source-map-import.c >/dev/null
grep -E -q '#line 2 ".*debug map lib[.]yl"' build/debug-source-map-import.c
./build/ylang build tests/debug-source-map-import.yl -o build/test-debug-source-map-import >/dev/null
[ "$(./build/test-debug-source-map-import)" = "42" ]

# Launch the native debugger against a source-mapped debug build and exit cleanly.
if command -v gdb >/dev/null 2>&1; then
    printf 'quit\n' | ./build/ylang debug tests/debug-source-map.yl -o build/debug-launch-test > build/debug-launch.out 2>&1
elif command -v lldb >/dev/null 2>&1; then
    printf 'quit\n' | ./build/ylang debug tests/debug-source-map.yl -o build/debug-launch-test > build/debug-launch.out 2>&1
else
    echo "SKIP: GDB/LLDB is not installed; install one to run debugger launch coverage."
fi
if [ -f build/debug-launch.out ]; then
    grep -Fq "Debug build succeeded: build/debug-launch-test" build/debug-launch.out
fi

# Missing native debuggers must be reported before compilation, without leaving an artifact.
case "$(uname -s)" in
    Darwin|MINGW*|MSYS*|CYGWIN*) ;;
    *)
        mkdir -p build/no-debugger-bin
        if PATH="$PWD/build/no-debugger-bin" ./build/ylang debug tests/debug-source-map.yl \
            -o build/debug-without-engine > build/debug-without-engine.out 2>&1; then
            echo "FAIL: debug succeeded without GDB or LLDB" >&2
            exit 1
        else
            debug_status=$?
        fi
        test "$debug_status" -eq 127
        grep -Fq "neither GDB nor LLDB was found" build/debug-without-engine.out
        test ! -e build/debug-without-engine
        ;;
esac

# On Linux, verify that the driver selects LLDB when GDB is absent from PATH.
case "$(uname -s)" in
    Darwin|MINGW*|MSYS*|CYGWIN*) ;;
    *)
        mkdir -p build/debugger-fallback-bin
        cat > build/debugger-fallback-bin/gcc <<'EOF'
#!/bin/sh
PATH="$YLANG_TEST_REAL_PATH" exec "$YLANG_TEST_REAL_GCC" "$@"
EOF
        cat > build/debugger-fallback-bin/lldb <<'EOF'
#!/bin/sh
printf 'YLANG_TEST_FAKE_LLDB\n'
exit 0
EOF
        chmod +x build/debugger-fallback-bin/gcc build/debugger-fallback-bin/lldb
        printf 'quit\n' | YLANG_TEST_REAL_PATH="$PATH" \
            YLANG_TEST_REAL_GCC="$(command -v gcc)" \
            PATH="$PWD/build/debugger-fallback-bin" \
            ./build/ylang debug tests/debug-source-map.yl \
            -o build/debug-lldb-fallback > build/debug-lldb-fallback.out 2>&1
        grep -Fq 'YLANG_TEST_FAKE_LLDB' build/debug-lldb-fallback.out
        ;;
esac

if ./build/ylang check tests/await-type-error.yl > build/await-type-error.out 2>&1; then
    echo "FAIL: await accepted an integer instead of an http_task" >&2
    exit 1
fi
grep -q 'E2123' build/await-type-error.out

# HTTP integration runs its loopback server in-process to avoid background process leakage.
# Voice builtins are type-checked by the compiler without requiring audio dev packages.
./build/ylang check tests/voice-builtins.yl >/dev/null
if ./build/ylang check tests/voice-invalid-builtins.yl > build/voice-invalid.out 2>&1; then
    echo "FAIL: invalid Voice builtin calls were accepted" >&2
    exit 1
fi
grep -q 'E2130' build/voice-invalid.out
grep -q 'E2132' build/voice-invalid.out

./build/ylang check tests/tui-builtins.yl >/dev/null
./build/ylang build tests/tui-builtins.yl -o build/tui-builtins-smoke >/dev/null
./build/ylang emit-c tests/tui-builtins.yl -o build/tui-builtins-generated.c >/dev/null
grep -q 'yl_tui_set_fg' build/tui-builtins-generated.c
grep -q 'yl_tui_set_bg' build/tui-builtins-generated.c
grep -q 'yl_tui_reset_style' build/tui-builtins-generated.c
grep -q 'yl_tui_clear_line' build/tui-builtins-generated.c
grep -q 'yl_tui_scroll' build/tui-builtins-generated.c
grep -q 'yl_tui_bell' build/tui-builtins-generated.c
./build/ylang check examples/tui-menu.yl >/dev/null
./build/ylang build examples/tui-menu.yl -o build/tui-menu-smoke >/dev/null
python3 tests/run_tui_integration.py
python3 tests/run_http_integration.py
python3 tests/benchmark-smoke.py
if ./build/ylang > build/no-args.out 2>&1; then
    echo "FAIL: ylang without arguments should return usage error" >&2
    exit 1
else
    usage_status=$?
    [ "$usage_status" -eq 64 ]
fi
if ./build/ylang fix tests/typo-print.yl > build/fix-missing-output.out 2>&1; then
    echo "FAIL: fix worked without an explicit output path" >&2
    exit 1
fi
grep -q 'requires -o' build/fix-missing-output.out

# Embedded NUL bytes must not silently truncate source parsing.
printf 'function main() -> int { return 0; }\000function main() -> int { return 1; }\n' > build/embedded-nul.yl
if ./build/ylang check build/embedded-nul.yl > build/embedded-nul.out 2>&1; then
    echo "FAIL: source containing an embedded NUL byte was accepted" >&2
    exit 1
fi
grep -q 'contains a NUL byte' build/embedded-nul.out

# C-backed strings are NUL-terminated: reject escaped zero bytes instead of
# silently truncating a source literal or f-string at runtime.
cat > build/string-nul-literal.yl <<'EOF'
function main() -> int {
    let string value = "before\0after";
    return 0;
}
EOF
if ./build/ylang check build/string-nul-literal.yl > build/string-nul-literal.out 2>&1; then
    echo "FAIL: a string literal containing an escaped NUL byte was accepted" >&2
    exit 1
fi
grep -q 'E2015' build/string-nul-literal.out

cat > build/fstring-nul-literal.yl <<'EOF'
function main() -> int {
    let int value = 1;
    print(f"before\0{value}");
    return 0;
}
EOF
if ./build/ylang check build/fstring-nul-literal.yl > build/fstring-nul-literal.out 2>&1; then
    echo "FAIL: f-string text containing an escaped NUL byte was accepted" >&2
    exit 1
fi
grep -q 'E2015' build/fstring-nul-literal.out

cat > build/char-zero-literal.yl <<'EOF'
function main() -> int {
    let char zero = '\0';
    return 0;
}
EOF
./build/ylang check build/char-zero-literal.yl >/dev/null

cat > build/char-zero-to-string.yl <<'EOF'
function main() -> int {
    print(to_string('\0'));
    return 0;
}
EOF
./build/ylang build build/char-zero-to-string.yl -o build/char-zero-to-string >/dev/null
if ./build/char-zero-to-string > build/char-zero-to-string.out 2>&1; then
    echo "FAIL: converting a zero char to a string silently truncated" >&2
    exit 1
else
    char_string_status=$?
    [ "$char_string_status" -eq 70 ]
fi
grep -q 'formatted string contains a NUL byte' build/char-zero-to-string.out

cat > build/fstring-char-zero.yl <<'EOF'
function main() -> int {
    let char zero = '\0';
    print(f"value={zero}");
    return 0;
}
EOF
./build/ylang build build/fstring-char-zero.yl -o build/fstring-char-zero >/dev/null
if ./build/fstring-char-zero > build/fstring-char-zero.out 2>&1; then
    echo "FAIL: formatting a zero char into an f-string silently truncated" >&2
    exit 1
else
    fstring_char_status=$?
    [ "$fstring_char_status" -eq 70 ]
fi
grep -q 'formatted string contains a NUL byte' build/fstring-char-zero.out

cat > build/input-nul.yl <<'EOF'
function main() -> int {
    print(io.read_line());
    return 0;
}
EOF
./build/ylang build build/input-nul.yl -o build/input-nul >/dev/null
if printf 'left\000right\n' | ./build/input-nul > build/input-nul.out 2>&1; then
    echo "FAIL: io.read_line silently truncated an input line at NUL" >&2
    exit 1
else
    input_nul_status=$?
    [ "$input_nul_status" -eq 70 ]
fi
grep -q 'standard input line contains a NUL byte' build/input-nul.out

# Excessively nested expressions must fail with a parser diagnostic, not a crash.
{
    printf 'function main() -> int { return '
    depth=0
    while [ "$depth" -lt 1000 ]; do
        printf '('
        depth=$((depth + 1))
    done
    printf '0'
    while [ "$depth" -gt 0 ]; do
        printf ')'
        depth=$((depth - 1))
    done
    printf '; }\n'
} > build/deep-expression-nesting.yl
if ./build/ylang check build/deep-expression-nesting.yl > build/deep-expression-nesting.out 2>&1; then
    echo "FAIL: excessively nested expression was accepted" >&2
    exit 1
else
    nesting_status=$?
    if [ "$nesting_status" -ne 1 ]; then
        echo "FAIL: expected a parser diagnostic exit status of 1, got $nesting_status" >&2
        exit 1
    fi
fi
grep -q 'E1017' build/deep-expression-nesting.out

# print() must keep its own stable diagnostic code.
cat > build/empty-print.yl <<'EOF'
function main() -> int {
    print();
    return 0;
}
EOF
if ./build/ylang check build/empty-print.yl > build/empty-print.out 2>&1; then
    echo "FAIL: print() without values was accepted" >&2
    exit 1
fi
grep -q 'E1015' build/empty-print.out
grep -q 'print() needs at least one value' build/empty-print.out
if grep -qi 'segmentation fault' build/deep-expression-nesting.out; then
    echo "FAIL: deeply nested expression crashed the compiler" >&2
    exit 1
fi

./build/ylang check examples/demo.yl
./build/ylang build examples/demo.yl -o build/test-demo >/dev/null
./build/test-demo > build/test-demo.out
diff -u tests/expected-demo.txt build/test-demo.out

# Calls, arithmetic operands, struct initializers, and array initializers evaluate left to right.
./build/ylang check tests/evaluation-order.yl >/dev/null
./build/ylang build tests/evaluation-order.yl -o build/test-evaluation-order >/dev/null
./build/test-evaluation-order > build/evaluation-order.out
diff -u tests/expected-evaluation-order.txt build/evaluation-order.out

# Safe auto-fix: replace a common typo in code, but leave strings/comments alone.
./build/ylang fix tests/typo-print.yl -o build/typo-print-fixed.yl > build/fix.out 2> build/fix.err
grep -q "replaced 'pritn' with 'print'" build/fix.err
grep -q 'print(age);' build/typo-print-fixed.yl
grep -q 'The literal word pritn must remain unchanged.' build/typo-print-fixed.yl
grep -q 'pritn(age) inside a comment' build/typo-print-fixed.yl
grep -q 'pritn(age);' tests/typo-print.yl
./build/ylang check build/typo-print-fixed.yl >/dev/null
./build/ylang build build/typo-print-fixed.yl -o build/test-typo-print >/dev/null
./build/test-typo-print > build/test-typo-print.out
diff -u tests/expected-typo-print.txt build/test-typo-print.out

# Do not rewrite a deliberately declared function called pritn.
./build/ylang fix tests/declared-pritn.yl -o build/declared-pritn-fixed.yl > build/declared-fix.out 2>&1
cmp tests/declared-pritn.yl build/declared-pritn-fixed.yl

./build/ylang build examples/types.yl -o build/test-types >/dev/null
./build/test-types > build/test-types.out
diff -u tests/expected-types.txt build/test-types.out

./build/ylang build tests/int-min.yl -o build/test-int-min >/dev/null
./build/test-int-min > build/int-min.out
diff -u tests/expected-int-min.txt build/int-min.out

./build/ylang build examples/conditions.yl -o build/test-conditions >/dev/null
./build/test-conditions > build/test-conditions.out
diff -u tests/expected-conditions.txt build/test-conditions.out

./build/ylang check tests/branch-init.yl >/dev/null

# Definite initialization merges nested if/else paths, but not a one-sided assignment.
cat > build/branch-init-nested.yl <<'EOF'
function main() -> int {
    let mut int score;
    if (true) {
        if (false) {
            score = 10;
        } else {
            score = 20;
        }
    } else {
        score = 30;
    }
    print(score);
    return 0;
}
EOF
./build/ylang check build/branch-init-nested.yl >/dev/null

cat > build/branch-init-missing-else.yl <<'EOF'
function main() -> int {
    let mut int score;
    if (true) {
        score = 10;
    }
    print(score);
    return 0;
}
EOF
if ./build/ylang check build/branch-init-missing-else.yl > build/branch-init-missing-else.out 2>&1; then
    echo "FAIL: a variable assigned on only one if path was accepted" >&2
    exit 1
fi
grep -q 'E2021' build/branch-init-missing-else.out
if ./build/ylang check tests/type-error.yl > build/type-error.out 2>&1; then
    echo "FAIL: type-error.yl was accepted" >&2
    exit 1
fi
grep -q 'E2001' build/type-error.out
grep -q "Did you mean 'print(value);'" build/type-error.out
grep -q 'check failed with' build/type-error.out
if grep -q 'no executable was produced' build/type-error.out; then
    echo "FAIL: check reported a build-only message" >&2
    exit 1
fi

rm -f build/invalid-program
if ./build/ylang build tests/type-error.yl -o build/invalid-program > build/build-type-error.out 2>&1; then
    echo "FAIL: build accepted invalid source" >&2
    exit 1
fi
grep -q 'build failed with' build/build-type-error.out
grep -q 'no executable was produced' build/build-type-error.out
if [ -e build/invalid-program ]; then
    echo "FAIL: invalid source produced an executable" >&2
    exit 1
fi

if ./build/ylang check tests/const-assignment.yl > build/const-assignment.out 2>&1; then
    echo "FAIL: assignment to const was accepted" >&2
    exit 1
fi
grep -q 'E2022' build/const-assignment.out
grep -q "Keep 'const' and remove this assignment" build/const-assignment.out

if ./build/ylang check tests/missing-semicolon.yl > build/missing-semicolon.out 2>&1; then
    echo "FAIL: missing semicolon was accepted" >&2
    exit 1
fi
grep -q 'E1006' build/missing-semicolon.out
grep -q "missing ';' before this token" build/missing-semicolon.out

# E1002 is reserved for malformed switch arms; generic parser expectations use E1006.
cat > build/switch-missing-arm.yl <<'EOF'
fn int main() {
    let int value = 1;
    switch (value) {
        print(value);
    }
    return 0;
}
EOF
if ./build/ylang check build/switch-missing-arm.yl > build/switch-missing-arm.out 2>&1; then
    echo "FAIL: switch body without case/default was accepted" >&2
    exit 1
fi
grep -q 'E1002' build/switch-missing-arm.out
if grep -q 'E1006' build/switch-missing-arm.out; then
    echo "FAIL: switch-arm diagnostic used the generic parser code" >&2
    exit 1
fi

if ./build/ylang check tests/uninitialized.yl > build/uninitialized.out 2>&1; then
    echo "FAIL: uninitialized read was accepted" >&2
    exit 1
fi
grep -q 'E2021' build/uninitialized.out

./build/ylang build tests/div-zero.yl -o build/test-div-zero >/dev/null
set +e
./build/test-div-zero > build/div-zero.out 2>&1
status=$?
set -e
[ "$status" -eq 70 ]
grep -q 'integer division by zero' build/div-zero.out

./build/ylang build tests/overflow.yl -o build/test-overflow >/dev/null
set +e
./build/test-overflow > build/overflow.out 2>&1
status=$?
set -e
[ "$status" -eq 70 ]
grep -q 'integer overflow in addition' build/overflow.out

if command -v clang >/dev/null 2>&1; then
    ./build/ylang build examples/demo.yl -o build/test-demo-clang --cc clang >/dev/null
    ./build/test-demo-clang > build/test-demo-clang.out
    diff -u tests/expected-demo.txt build/test-demo-clang.out
fi


# Pure Game2D helpers currently share the SDL2-linked game2d module.
# Skip this integration test when the SDL2 development package is unavailable.
if command -v pkg-config >/dev/null 2>&1 && pkg-config --exists sdl2; then
    cat > build/game2d-collision.yl <<'EOF'
from game2d.yl import game2d_rects_overlap, game2d_point_in_rect;
function main() -> int {
    print(game2d_rects_overlap(0, 0, 10, 10, 5, 5, 10, 10));
    print(game2d_rects_overlap(0, 0, 10, 10, 10, 0, 4, 4));
    print(game2d_rects_overlap(0, 0, 0, 10, 5, 5, 10, 10));
    print(game2d_point_in_rect(5, 5, 0, 0, 10, 10));
    print(game2d_point_in_rect(10, 5, 0, 0, 10, 10));
    return 0;
}
EOF
    YLANG_PATH=stdlib ./build/ylang check build/game2d-collision.yl >/dev/null
    YLANG_PATH=stdlib ./build/ylang build build/game2d-collision.yl -o build/test-game2d-collision >/dev/null
    ./build/test-game2d-collision > build/game2d-collision.out
    printf 'true\nfalse\nfalse\ntrue\nfalse\n' > build/game2d-collision.expected
    diff -u build/game2d-collision.expected build/game2d-collision.out
else
    echo "SKIP: Game2D collision integration test requires SDL2 development files and pkg-config." >&2
fi

# Global negative literals and negative array elements must remain C constant expressions.
cat > build/global-negative-initializers.yl <<'EOF'
let int global_negative = -5;
let int global_minimum = -9223372036854775808;
let int values[] = [-1, -2];
function main() -> int {
    print(global_negative, global_minimum, values[0]);
    return 0;
}
EOF
./build/ylang check build/global-negative-initializers.yl >/dev/null
./build/ylang build build/global-negative-initializers.yl -o build/test-global-negative-initializers >/dev/null
./build/test-global-negative-initializers > build/global-negative-initializers.out
printf '%s\n' '-5 -9223372036854775808 -1' > build/global-negative-initializers.expected
diff -u build/global-negative-initializers.expected build/global-negative-initializers.out

# Struct equality is rejected by sema rather than passed to the generated-C compiler.
cat > build/struct-equality-error.yl <<'EOF'
struct Point { int x; int y; }
function main() -> int {
    let Point left = Point(1, 2);
    let Point right = Point(1, 2);
    if (left == right) { print("same"); }
    return 0;
}
EOF
if ./build/ylang check build/struct-equality-error.yl > build/struct-equality-error.out 2>&1; then
    echo "FAIL: struct equality should be rejected until structural equality is implemented" >&2
    exit 1
fi
grep -q 'E2036' build/struct-equality-error.out
grep -q 'Struct values do not support equality comparisons yet' build/struct-equality-error.out
if ./build/ylang build build/struct-equality-error.yl -o build/struct-equality-error > build/struct-equality-build.out 2>&1; then
    echo "FAIL: build accepted unsupported struct equality" >&2
    exit 1
fi
if grep -Eqi 'invalid operands|initializer element is not constant' build/struct-equality-build.out; then
    echo "FAIL: struct equality escaped semantic checking and failed in the C compiler" >&2
    cat build/struct-equality-build.out >&2
    exit 1
fi

# Enum type mismatch diagnostics should name the actual declared enum types.
cat > build/enum-type-mismatch.yl <<'EOF'
enum Direction { North, East }
enum Color { Red, Blue }
function main() -> int {
    let Direction facing = Color.Red;
    return 0;
}
EOF
if ./build/ylang check build/enum-type-mismatch.yl > build/enum-type-mismatch.out 2>&1; then
    echo "FAIL: assigning one enum type to another should be rejected" >&2
    exit 1
fi
grep -q 'E2001' build/enum-type-mismatch.out
grep -q 'Direction' build/enum-type-mismatch.out
grep -q 'Color' build/enum-type-mismatch.out
if grep -q '<enum>' build/enum-type-mismatch.out; then
    echo "FAIL: enum mismatch diagnostic printed a generic <enum> placeholder" >&2
    cat build/enum-type-mismatch.out >&2
    exit 1
fi

# Chained postfix syntax is parsed as a single expression; semantic errors stay focused.
cat > build/postfix-index-member.yl <<'EOF'
function main() -> int {
    let int arr[] = [1, 2];
    print(arr[1].x);
    return 0;
}
EOF
if ./build/ylang check build/postfix-index-member.yl > build/postfix-index-member.out 2>&1; then
    echo "FAIL: member access on an int should be rejected semantically" >&2
    exit 1
fi
grep -q 'E2076' build/postfix-index-member.out
if grep -q 'E1002' build/postfix-index-member.out; then
    echo "FAIL: arr[index].field caused cascading parser errors" >&2
    cat build/postfix-index-member.out >&2
    exit 1
fi

cat > build/postfix-chain.yl <<'EOF'
function main() -> int {
    let int a = 1;
    print(a.b.c);
    return 0;
}
EOF
if ./build/ylang check build/postfix-chain.yl > build/postfix-chain.out 2>&1; then
    echo "FAIL: member access on an int should be rejected semantically" >&2
    exit 1
fi
grep -q 'E2076' build/postfix-chain.out
if grep -q 'E1002' build/postfix-chain.out; then
    echo "FAIL: a.b.c caused cascading parser errors" >&2
    cat build/postfix-chain.out >&2
    exit 1
fi

# Distinct semantic failures should have distinct stable diagnostic codes.
cat > build/invalid-increment-target.yl <<'EOF'
function main() -> int {
    print(1++);
    return 0;
}
EOF
if ./build/ylang check build/invalid-increment-target.yl > build/invalid-increment-target.out 2>&1; then
    echo "FAIL: invalid increment target was accepted" >&2
    exit 1
fi
grep -q 'E2093' build/invalid-increment-target.out

cat > build/array-argument-type.yl <<'EOF'
function total(int values[]) -> int {
    return length(values);
}
function main() -> int {
    let int scalar = 1;
    total(scalar);
    return 0;
}
EOF
if ./build/ylang check build/array-argument-type.yl > build/array-argument-type.out 2>&1; then
    echo "FAIL: scalar was accepted as an array argument" >&2
    exit 1
fi
grep -q 'E2094' build/array-argument-type.out

cat > build/plus-equal-bool.yl <<'EOF'
function main() -> int {
    let mut bool enabled = true;
    enabled += false;
    return 0;
}
EOF
if ./build/ylang check build/plus-equal-bool.yl > build/plus-equal-bool.out 2>&1; then
    echo "FAIL: += accepted a boolean target" >&2
    exit 1
fi
grep -q 'E2095' build/plus-equal-bool.out

cat > build/length-non-array.yl <<'EOF'
function main() -> int {
    let int value = 5;
    print(length(value));
    return 0;
}
EOF
if ./build/ylang check build/length-non-array.yl > build/length-non-array.out 2>&1; then
    echo "FAIL: length accepted a non-array value" >&2
    exit 1
fi
grep -q 'E2096' build/length-non-array.out

cat > build/math-wrong-arity.yl <<'EOF'
function main() -> int {
    let float value = math.sqrt();
    print(value);
    return 0;
}
EOF
if ./build/ylang check build/math-wrong-arity.yl > build/math-wrong-arity.out 2>&1; then
    echo "FAIL: math.sqrt accepted a missing argument" >&2
    exit 1
fi
grep -q 'E2097' build/math-wrong-arity.out

cat > build/math-non-float.yl <<'EOF'
function main() -> int {
    let float value = math.sqrt(9);
    print(value);
    return 0;
}
EOF
if ./build/ylang check build/math-non-float.yl > build/math-non-float.out 2>&1; then
    echo "FAIL: math.sqrt accepted an int without explicit conversion" >&2
    exit 1
fi
grep -q 'E2098' build/math-non-float.out

cat > build/array-element-type.yl <<'EOF'
function total(int values[]) -> int {
    return length(values);
}
function main() -> int {
    let string names[] = ["Ada"];
    total(names);
    return 0;
}
EOF
if ./build/ylang check build/array-element-type.yl > build/array-element-type.out 2>&1; then
    echo "FAIL: function accepted an array with the wrong element type" >&2
    exit 1
fi
grep -q 'E2099' build/array-element-type.out

# User-defined enums have distinct types and can be passed, compared, and lowered.
cat > build/enum-basic.yl <<'EOF'
enum Direction { North, East, South, West }
function is_east(Direction direction) -> bool {
    return direction == Direction.East;
}
function main() -> int {
    let Direction facing = Direction.North;
    if (facing == Direction.North) { print("north"); }
    if (is_east(Direction.East)) { print("east"); }
    if (facing != Direction.South) { print("not-south"); }
    match (facing) {
        Direction.North -> { print("match-north"); }
        Direction.East -> { print("match-east"); }
        Direction.South -> { print("match-south"); }
        Direction.West -> { print("match-west"); }
    }
    return 0;
}
EOF
./build/ylang check build/enum-basic.yl >/dev/null
./build/ylang build build/enum-basic.yl -o build/test-enum-basic >/dev/null
./build/test-enum-basic > build/enum-basic.out
printf 'north\neast\nnot-south\nmatch-north\n' > build/enum-basic.expected
diff -u build/enum-basic.expected build/enum-basic.out
cat > build/enum-non-exhaustive.yl <<'EOF'
enum Direction { North, East, South }
function main() -> int {
    let Direction facing = Direction.North;
    match (facing) {
        Direction.North -> { print("north"); }
        Direction.East -> { print("east"); }
    }
    return 0;
}
EOF
if ./build/ylang check build/enum-non-exhaustive.yl > build/enum-non-exhaustive.out 2>&1; then
    echo "FAIL: non-exhaustive enum match was accepted" >&2
    exit 1
fi
grep -q 'E2063' build/enum-non-exhaustive.out
cat > build/enum-mismatch.yl <<'EOF'
enum Direction { North, East }
enum Color { Red, Blue }
function main() -> int {
    let Direction direction = Color.Red;
    return 0;
}
EOF
if ./build/ylang check build/enum-mismatch.yl > build/enum-mismatch.out 2>&1; then
    echo "FAIL: assigning one enum type to another was accepted" >&2
    exit 1
fi
cat > build/enum-unknown-variant.yl <<'EOF'
enum Direction { North, East }
function main() -> int {
    let Direction direction = Direction.West;
    return 0;
}
EOF
if ./build/ylang check build/enum-unknown-variant.yl > build/enum-unknown-variant.out 2>&1; then
    echo "FAIL: unknown enum variant was accepted" >&2
    exit 1
fi
grep -q 'E2080' build/enum-unknown-variant.out

# Public enum example must type-check and execute as documented.
./build/ylang check examples/enums.yl >/dev/null
./build/ylang build examples/enums.yl -o build/test-enums-example >/dev/null
./build/test-enums-example > build/enums-example.out
printf 'vertical\nnorth\n' > build/enums-example.expected
diff -u build/enums-example.expected build/enums-example.out

cat > build/enum-wrong-match-type.yl <<'EOF'
enum Direction { North, East }
enum Color { Red, Blue }
function main() -> int {
    let Direction facing = Direction.North;
    match (facing) {
        Color.Red -> { print("red"); }
        Direction.East -> { print("east"); }
    }
    return 0;
}
EOF
if ./build/ylang check build/enum-wrong-match-type.yl > build/enum-wrong-match-type.out 2>&1; then
    echo "FAIL: match accepted a variant from another enum" >&2
    exit 1
fi
grep -q 'E2058' build/enum-wrong-match-type.out

cat > build/enum-duplicate-arm.yl <<'EOF'
enum Direction { North, East }
function main() -> int {
    let Direction facing = Direction.North;
    match (facing) {
        Direction.North -> { print("north"); }
        Direction.North -> { print("again"); }
        Direction.East -> { print("east"); }
    }
    return 0;
}
EOF
if ./build/ylang check build/enum-duplicate-arm.yl > build/enum-duplicate-arm.out 2>&1; then
    echo "FAIL: duplicate enum match arm was accepted" >&2
    exit 1
fi
grep -q 'E2059' build/enum-duplicate-arm.out

# C-like switch supports integer and enum selectors, one-shot evaluation, and no fallthrough.
cat > build/switch-basic.yl <<'EOF'
enum Direction { North, East, South }
let mut int selector_calls = 0;
function select_value() -> int {
    selector_calls = selector_calls + 1;
    return 2;
}
function main() -> int {
    switch (select_value()) {
        case 1:
            print("one");
            break;
        case 2:
            print("two");
            break;
        default:
            print("other");
            break;
    }
    let Direction facing = Direction.East;
    switch (facing) {
        case Direction.North:
            print("north");
            break;
        case Direction.East:
            print("east");
            break;
        default:
            print("other-direction");
            break;
    }
    print(selector_calls);
    return 0;
}
EOF
./build/ylang check build/switch-basic.yl >/dev/null
./build/ylang build build/switch-basic.yl -o build/test-switch-basic >/dev/null
./build/test-switch-basic > build/switch-basic.out
printf 'two\neast\n1\n' > build/switch-basic.expected
diff -u build/switch-basic.expected build/switch-basic.out

# Switch arms terminate implicitly: no fallthrough, constant expressions are
# accepted as labels, and default may appear before later case labels.
cat > build/switch-no-fallthrough.yl <<'EOF'
function main() -> int {
    switch (2) {
        case 1:
            print("one");
        default:
            print("default");
        case 1 + 1:
            print("two");
    }
    print("after");
    return 0;
}
EOF
./build/ylang check build/switch-no-fallthrough.yl >/dev/null
./build/ylang build build/switch-no-fallthrough.yl -o build/test-switch-no-fallthrough >/dev/null
./build/test-switch-no-fallthrough > build/switch-no-fallthrough.out
printf 'two\nafter\n' > build/switch-no-fallthrough.expected
diff -u build/switch-no-fallthrough.expected build/switch-no-fallthrough.out

# The public switch example must type-check, build, and execute as documented.
./build/ylang check examples/switch.yl >/dev/null
./build/ylang build examples/switch.yl -o build/test-switch-example >/dev/null
./build/test-switch-example > build/switch-example.out
printf 'second\n' > build/switch-example.expected
diff -u build/switch-example.expected build/switch-example.out

# Fixed-width selectors enforce case ranges, including signed minima and u32 maxima.
cat > build/switch-fixed-width.yl <<'EOF'
function main() -> int {
    let i8 small = i8(-128);
    switch (small) {
        case -128: print("i8-min"); break;
        default: print("wrong-i8"); break;
    }
    let u32 wide = u32(4294967295);
    switch (wide) {
        case 4294967295: print("u32-max"); break;
        default: print("wrong-u32"); break;
    }
    return 0;
}
EOF
./build/ylang check build/switch-fixed-width.yl >/dev/null
./build/ylang build build/switch-fixed-width.yl -o build/test-switch-fixed-width >/dev/null
./build/test-switch-fixed-width > build/switch-fixed-width.out
printf 'i8-min\nu32-max\n' > build/switch-fixed-width.expected
diff -u build/switch-fixed-width.expected build/switch-fixed-width.out

cat > build/switch-case-range.yl <<'EOF'
function main() -> int {
    let i8 small = i8(1);
    switch (small) {
        case 128: break;
    }
    return 0;
}
EOF
if ./build/ylang check build/switch-case-range.yl > build/switch-case-range.out 2>&1; then
    echo "FAIL: out-of-range switch case was accepted" >&2
    exit 1
fi
grep -q 'E2184' build/switch-case-range.out

cat > build/switch-u64-selector.yl <<'EOF'
function main() -> int {
    let u64 wide = u64(1);
    switch (wide) { case 1: break; }
    return 0;
}
EOF
if ./build/ylang check build/switch-u64-selector.yl > build/switch-u64-selector.out 2>&1; then
    echo "FAIL: u64 switch selector was accepted" >&2
    exit 1
fi
grep -q 'E2180' build/switch-u64-selector.out


# break exits the nearest switch; continue still targets the nearest loop.
cat > build/switch-nested-control.yl <<'EOF'
function main() -> int {
    let mut int count = 0;
    loop() {
        count = count + 1;
        switch (count) {
            case 1:
                print("continue");
                continue;
            case 2:
                switch (count) {
                    case 2:
                        print("nested");
                        break;
                    default:
                        print("wrong");
                        break;
                }
                break;
            default:
                break;
        }
        if (count == 2) { break; }
    }
    print(count);
    return 0;
}
EOF
./build/ylang check build/switch-nested-control.yl >/dev/null
./build/ylang build build/switch-nested-control.yl -o build/test-switch-nested-control >/dev/null
./build/test-switch-nested-control > build/switch-nested-control.out
printf 'continue\nnested\n2\n' > build/switch-nested-control.expected
diff -u build/switch-nested-control.expected build/switch-nested-control.out

# A continue inside switch still targets the surrounding for loop.
cat > build/switch-for-continue.yl <<'EOF'
function main() -> int {
    for (let mut int index = 0; index < 3; index = index + 1) {
        switch (index) {
            case 0:
                print("skip");
                continue;
            default:
                print(index);
                break;
        }
        print("tail");
    }
    return 0;
}
EOF
./build/ylang check build/switch-for-continue.yl >/dev/null
./build/ylang build build/switch-for-continue.yl -o build/test-switch-for-continue >/dev/null
./build/test-switch-for-continue > build/switch-for-continue.out
printf 'skip\n1\ntail\n2\ntail\n' > build/switch-for-continue.expected
diff -u build/switch-for-continue.expected build/switch-for-continue.out

# A continue arm does not reach the post-switch join. The only path reaching
# the return initializes result, so definite-initialization analysis must accept it.
cat > build/switch-continue-flow.yl <<'EOF'
function choose(int selector) -> int {
    let mut int result;
    while (selector >= 0) {
        switch (selector) {
            case 1:
                result = 42;
                break;
            default:
                continue;
        }
        return result;
    }
    return 0;
}
function main() -> int {
    print(choose(1));
    return 0;
}
EOF
./build/ylang check build/switch-continue-flow.yl >/dev/null
./build/ylang build build/switch-continue-flow.yl -o build/test-switch-continue-flow >/dev/null
./build/test-switch-continue-flow > build/switch-continue-flow.out
printf '42\n' > build/switch-continue-flow.expected
diff -u build/switch-continue-flow.expected build/switch-continue-flow.out

# break in a switch outside a loop is valid and cleans arm-local owned values.
cat > build/switch-owned-break.yl <<'EOF'
function main() -> int {
    switch (1) {
        case 1:
            {
                let owned_string message = string.own("owned");
                print(message);
                break;
            }
        default:
            print("wrong");
            break;
    }
    return 0;
}
EOF
./build/ylang check build/switch-owned-break.yl >/dev/null
./build/ylang build build/switch-owned-break.yl -o build/test-switch-owned-break >/dev/null
YLANG_MEMORY_STATS=1 ./build/test-switch-owned-break > build/switch-owned-break.out 2> build/switch-owned-break.err
printf 'owned\n' > build/switch-owned-break.expected
diff -u build/switch-owned-break.expected build/switch-owned-break.out
grep -Eq 'YLang memory stats: tracked_allocations=0 tracked_bytes=0' build/switch-owned-break.err

# Return-only switch arms must not contaminate state reaching after the switch.
# This also checks a nested switch whose every arm returns.
cat > build/switch-return-flow.yl <<'EOF'
function initialized_after_return(int selector) -> int {
    let mut int result;
    switch (selector) {
        case 1:
            return 10;
        default:
            result = 42;
    }
    return result;
}

function keep_owned_after_return(int selector) -> int {
    let owned_string original = string.own("kept");
    switch (selector) {
        case 1:
            let owned_string returned = move(original);
            return 1;
        default:
            break;
    }
    print(original);
    return 0;
}

function nested_switch_return(int outer, int inner) -> int {
    switch (outer) {
        case 1:
            switch (inner) {
                case 1: return 11;
                default: return 12;
            }
        default:
            return 13;
    }
}

function main() -> int {
    print(initialized_after_return(0));
    keep_owned_after_return(0);
    print(nested_switch_return(1, 1));
    return 0;
}
EOF
./build/ylang check build/switch-return-flow.yl >/dev/null
./build/ylang build build/switch-return-flow.yl -o build/test-switch-return-flow >/dev/null
YLANG_MEMORY_STATS=1 ./build/test-switch-return-flow > build/switch-return-flow.out 2> build/switch-return-flow.err
printf '42\nkept\n11\n' > build/switch-return-flow.expected
diff -u build/switch-return-flow.expected build/switch-return-flow.out
grep -Eq 'YLang memory stats: tracked_allocations=0 tracked_bytes=0' build/switch-return-flow.err

# A return after break is unreachable and must not satisfy a non-void function.
cat > build/switch-unreachable-return.yl <<'EOF'
function invalid(int selector) -> int {
    switch (selector) {
        case 1:
            break;
            return 10;
        default:
            break;
            return 20;
    }
}
function main() -> int {
    return invalid(1);
}
EOF
if ./build/ylang check build/switch-unreachable-return.yl > build/switch-unreachable-return.out 2>&1; then
    echo "FAIL: unreachable returns after switch breaks satisfied function return analysis" >&2
    exit 1
fi
grep -q 'E2062' build/switch-unreachable-return.out

# Without default, the unmatched path must retain the uninitialized state.
cat > build/switch-no-default-init.yl <<'EOF'
function maybe_initialized(int selector) -> int {
    let mut int result;
    switch (selector) {
        case 1: result = 7;
    }
    return result;
}
function main() -> int { return maybe_initialized(2); }
EOF
if ./build/ylang check build/switch-no-default-init.yl > build/switch-no-default-init.out 2>&1; then
    echo "FAIL: switch without default hid an uninitialized unmatched path" >&2
    exit 1
fi

# A break exits the switch, so a move on that path must reach the post-switch join.
cat > build/switch-break-move-flow.yl <<'EOF'
function use_after_switch(int selector) -> int {
    let owned_string original = string.own("moved");
    switch (selector) {
        case 1:
            let owned_string taken = move(original);
            break;
        default:
            break;
    }
    print(original);
    return 0;
}
function main() -> int { return use_after_switch(1); }
EOF
if ./build/ylang check build/switch-break-move-flow.yl > build/switch-break-move-flow.out 2>&1; then
    echo "FAIL: switch break path lost its moved ownership state" >&2
    exit 1
fi

# Reject duplicate, non-constant, incompatible, and duplicate-default cases.
cat > build/switch-duplicate-case.yl <<'EOF'
function main() -> int {
    let int value = 2;
    switch (value) {
        case 1 + 1: break;
        case 2: break;
    }
    return 0;
}
EOF
if ./build/ylang check build/switch-duplicate-case.yl > build/switch-duplicate-case.out 2>&1; then
    echo "FAIL: duplicate switch case values were accepted" >&2
    exit 1
fi
grep -q 'E2185' build/switch-duplicate-case.out

cat > build/switch-duplicate-default.yl <<'EOF'
function main() -> int {
    switch (1) {
        default: break;
        default: break;
    }
    return 0;
}
EOF
if ./build/ylang check build/switch-duplicate-default.yl > build/switch-duplicate-default.out 2>&1; then
    echo "FAIL: duplicate switch defaults were accepted" >&2
    exit 1
fi
grep -q 'E2181' build/switch-duplicate-default.out

cat > build/switch-nonconstant-case.yl <<'EOF'
function main() -> int {
    let int value = 1;
    switch (value) {
        case value: break;
    }
    return 0;
}
EOF
if ./build/ylang check build/switch-nonconstant-case.yl > build/switch-nonconstant-case.out 2>&1; then
    echo "FAIL: non-constant switch case was accepted" >&2
    exit 1
fi
grep -q 'E2183' build/switch-nonconstant-case.out

cat > build/switch-wrong-enum.yl <<'EOF'
enum Direction { North, East }
enum Color { Red, Blue }
function main() -> int {
    let Direction direction = Direction.North;
    switch (direction) {
        case Color.Red: break;
        default: break;
    }
    return 0;
}
EOF
if ./build/ylang check build/switch-wrong-enum.yl > build/switch-wrong-enum.out 2>&1; then
    echo "FAIL: switch accepted a case from another enum" >&2
    exit 1
fi
grep -q 'E2182' build/switch-wrong-enum.out

cat > build/switch-unsupported-selector.yl <<'EOF'
function main() -> int {
    switch (true) {
        case 1: break;
    }
    return 0;
}
EOF
if ./build/ylang check build/switch-unsupported-selector.yl > build/switch-unsupported-selector.out 2>&1; then
    echo "FAIL: switch accepted a bool selector" >&2
    exit 1
fi
grep -q 'E2180' build/switch-unsupported-selector.out

cat > build/switch-break-outside.yl <<'EOF'
function main() -> int {
    break;
    return 0;
}
EOF
if ./build/ylang check build/switch-break-outside.yl > build/switch-break-outside.out 2>&1; then
    echo "FAIL: break outside loop/switch was accepted" >&2
    exit 1
fi
grep -q 'E2052' build/switch-break-outside.out

cat > build/switch-continue-outside-loop.yl <<'EOF'
function main() -> int {
    switch (1) {
        case 1: continue;
    }
    return 0;
}
EOF
if ./build/ylang check build/switch-continue-outside-loop.yl > build/switch-continue-outside-loop.out 2>&1; then
    echo "FAIL: continue outside a loop was accepted" >&2
    exit 1
fi
grep -q 'E2052' build/switch-continue-outside-loop.out


# Struct values: declaration, constructor, field access, parameters, and returns.
./build/ylang check examples/structs.yl >/dev/null
./build/ylang build examples/structs.yl -o build/test-structs-example >/dev/null
./build/test-structs-example > build/structs-example.out
printf '9 , 4\n' > build/structs-example.expected
diff -u build/structs-example.expected build/structs-example.out

# Mutable struct field assignment: update one field without changing the others.
cat > build/struct-field-assignment.yl <<'EOF'
struct Point { int x; int y; }
function main() -> int {
    let mut Point p = Point(2, 7);
    p.x = 12;
    p.x += 3;
    p.y++;
    print(p.x, ",", p.y);
    return 0;
}
EOF
./build/ylang check build/struct-field-assignment.yl >/dev/null
./build/ylang build build/struct-field-assignment.yl -o build/test-struct-field-assignment >/dev/null
./build/test-struct-field-assignment > build/struct-field-assignment.out
printf '15 , 8\n' > build/struct-field-assignment.expected
diff -u build/struct-field-assignment.expected build/struct-field-assignment.out

# Nested struct field writes should resolve through the root mutable struct variable.
cat > build/nested-struct-field-assignment.yl <<'EOF'
struct Position { int x; int y; }
struct Hero { Position pos; int hp; }
function main() -> int {
    let mut Hero hero = Hero(Position(2, 7), 100);
    hero.pos.x = 9;
    hero.pos.y += 3;
    hero.pos.x++;
    print(hero.pos.x, ",", hero.pos.y, ",", hero.hp);
    return 0;
}
EOF
./build/ylang check build/nested-struct-field-assignment.yl >/dev/null
./build/ylang build build/nested-struct-field-assignment.yl -o build/test-nested-struct-field-assignment >/dev/null
./build/test-nested-struct-field-assignment > build/nested-struct-field-assignment.out
printf '10 , 10 , 100\n' > build/nested-struct-field-assignment.expected
diff -u build/nested-struct-field-assignment.expected build/nested-struct-field-assignment.out

# Nested assignment still enforces the final field's type.
cat > build/nested-struct-field-type-error.yl <<'EOF'
struct Position { int x; int y; }
struct Hero { Position pos; }
function main() -> int {
    let Hero hero = Hero(Position(2, 7));
    hero.pos.x = "wrong";
    return 0;
}
EOF
if ./build/ylang check build/nested-struct-field-type-error.yl > build/nested-struct-field-type-error.out 2>&1; then
    echo "FAIL: nested struct field assignment accepted a mismatched type" >&2
    exit 1
fi
grep -q 'E2001' build/nested-struct-field-type-error.out

cat > build/struct-wrong-field-type.yl <<'EOF'
struct Point { int x; string label; }
function main() -> int {
    let Point p = Point("wrong", "origin");
    print(p.x);
    return 0;
}
EOF
if ./build/ylang check build/struct-wrong-field-type.yl > build/struct-wrong-field-type.out 2>&1; then
    echo "FAIL: struct constructor accepted a field type mismatch" >&2
    exit 1
fi
grep -q 'E2075' build/struct-wrong-field-type.out

cat > build/struct-unknown-field.yl <<'EOF'
struct Point { int x; int y; }
function main() -> int {
    let Point p = Point(1, 2);
    print(p.z);
    return 0;
}
EOF
if ./build/ylang check build/struct-unknown-field.yl > build/struct-unknown-field.out 2>&1; then
    echo "FAIL: unknown struct field was accepted" >&2
    exit 1
fi
grep -q 'E2077' build/struct-unknown-field.out

cat > build/struct-arity-error.yl <<'EOF'
struct Point { int x; int y; }
function main() -> int {
    let Point p = Point(1);
    print(p.x);
    return 0;
}
EOF
if ./build/ylang check build/struct-arity-error.yl > build/struct-arity-error.out 2>&1; then
    echo "FAIL: struct constructor accepted the wrong number of values" >&2
    exit 1
fi
grep -q 'E2074' build/struct-arity-error.out

# Standard math library: native calls, namespacing, and argument type checks.
./build/ylang check examples/math.yl >/dev/null
./build/ylang build examples/math.yl -o build/test-math >/dev/null
./build/test-math > build/test-math.out
diff -u tests/expected-math.txt build/test-math.out
if ./build/ylang check tests/math-type-error.yl > build/math-type-error.out 2>&1; then
    echo "FAIL: math.sqrt accepted an int argument without an explicit conversion" >&2
    exit 1
fi
grep -q 'Math functions require float arguments' build/math-type-error.out

# Fixed-size arrays: homogeneous initialization, indexed mutation, globals, and bounds checks.
./build/ylang check examples/arrays.yl >/dev/null
./build/ylang build examples/arrays.yl -o build/test-arrays >/dev/null
./build/test-arrays > build/test-arrays.out
diff -u tests/expected-arrays.txt build/test-arrays.out
./build/ylang build tests/array-out-of-bounds.yl -o build/test-array-oob >/dev/null
if ./build/test-array-oob > build/array-oob.out 2>&1; then
    echo "FAIL: out-of-bounds array access was accepted at runtime" >&2
    exit 1
else
    array_status=$?
    [ "$array_status" -eq 70 ]
fi
grep -q 'array index out of bounds' build/array-oob.out

if ./build/ylang check tests/array-scalar-init.yl > build/array-scalar-init.out 2>&1; then
    echo "FAIL: scalar initializer for an array was accepted" >&2
    exit 1
fi
grep -q 'Array declarations require an array literal initializer' build/array-scalar-init.out
if ./build/ylang check tests/array-mixed-types.yl > build/array-mixed-types.out 2>&1; then
    echo "FAIL: mixed-type array literal was accepted" >&2
    exit 1
fi
grep -q 'All array elements must have the same type' build/array-mixed-types.out

# Native optimization levels are selectable without changing source code.
YLANG_OPT_LEVEL=3 ./build/ylang build examples/loops.yl -o build/test-loops-o3 >/dev/null
./build/test-loops-o3 > build/loops-o3.out
diff -u tests/expected-loops.txt build/loops-o3.out
if YLANG_OPT_LEVEL=invalid ./build/ylang build examples/loops.yl -o build/invalid-opt > build/invalid-opt.out 2>&1; then
    echo "FAIL: invalid optimization level was accepted" >&2
    exit 1
fi
grep -q 'invalid YLANG_OPT_LEVEL' build/invalid-opt.out

# C-style for loops and condition-driven while loops.
./build/ylang check examples/loops.yl >/dev/null
./build/ylang build examples/loops.yl -o build/test-loops >/dev/null
./build/test-loops > build/loops.out
diff -u tests/expected-loops.txt build/loops.out
if ./build/ylang check tests/loop-condition-error.yl > build/loop-condition-error.out 2>&1; then
    echo "FAIL: while accepted a non-bool condition" >&2
    exit 1
fi
grep -q 'while condition must have type bool' build/loop-condition-error.out

# Text file I/O: writing returns a status, reading returns a string.
./build/ylang check tests/file-io.yl >/dev/null
./build/ylang build tests/file-io.yl -o build/test-file-io >/dev/null
./build/test-file-io > build/file-io.out
diff -u tests/expected-file-io.txt build/file-io.out
printf 'YLang file I/O' > build/io-expected.txt
cmp build/io-output.txt build/io-expected.txt

# Safe text I/O: recoverable read errors, empty-file success, and atomic replacement.
: > build/io-empty.txt
./build/ylang check tests/io-safe.yl >/dev/null
./build/ylang build tests/io-safe.yl -o build/test-io-safe >/dev/null
./build/test-io-safe > build/io-safe.out
diff -u tests/expected-io-safe.txt build/io-safe.out
printf 'second' > build/io-atomic-expected.txt
cmp build/io-atomic.txt build/io-atomic-expected.txt


# String standard library: replacement is non-overlapping and handles empty needles safely.
./build/ylang check examples/string-replace.yl >/dev/null
./build/ylang build examples/string-replace.yl -o build/test-string-replace >/dev/null
./build/test-string-replace > build/string-replace.out
diff -u tests/expected-string-replace.txt build/string-replace.out


# String line helpers support consuming newline-delimited filesystem listings.
YLANG_PATH=stdlib ./build/ylang check tests/string-lines.yl >/dev/null
YLANG_PATH=stdlib ./build/ylang build tests/string-lines.yl -o build/test-string-lines >/dev/null
./build/test-string-lines > build/string-lines.out
diff -u tests/expected-string-lines.txt build/string-lines.out

if ./build/ylang check tests/string-lines-invalid-index.yl > build/string-lines-invalid-index.out 2>&1; then
    echo "FAIL: string.line_at accepted a non-int index" >&2
    exit 1
fi
grep -Fq "string.line_at index must be an int" build/string-lines-invalid-index.out

# String standard library and stdin line input.
./build/ylang check examples/strings.yl >/dev/null
./build/ylang build examples/strings.yl -o build/test-strings >/dev/null
./build/test-strings > build/test-strings.out
diff -u tests/expected-strings.txt build/test-strings.out
if ./build/ylang check tests/string-type-error.yl > build/string-type-error.out 2>&1; then
    echo "FAIL: string.length accepted an int argument" >&2
    exit 1
fi
grep -q 'requires string arguments' build/string-type-error.out
./build/ylang check tests/read-line.yl >/dev/null
./build/ylang build tests/read-line.yl -o build/test-read-line >/dev/null
printf 'YLang\n' | ./build/test-read-line > build/read-line.out
diff -u tests/expected-read-line.txt build/read-line.out



# Path utilities and safe OS image-opening integration.
./build/ylang check examples/image-preview.yl >/dev/null
./build/ylang build examples/path-utils.yl -o build/test-path-utils >/dev/null
./build/test-path-utils > build/path-utils.out
diff -u tests/expected-path-utils.txt build/path-utils.out
if ./build/ylang check tests/path-type-error.yl > build/path-type-error.out 2>&1; then
    echo "FAIL: path.exists accepted a non-string argument" >&2
    exit 1
fi
grep -q 'requires string arguments' build/path-type-error.out

# Compound assignment evaluates an indexed lvalue exactly once.
./build/ylang check tests/array-compound-side-effect.yl >/dev/null
./build/ylang build tests/array-compound-side-effect.yl -o build/test-array-compound-side-effect >/dev/null
./build/test-array-compound-side-effect > build/array-compound-side-effect.out
diff -u tests/expected-array-compound-side-effect.txt build/array-compound-side-effect.out

# Capacity-aware vectors should handle larger declaration lists without quadratic copying.
: > build/many-globals.yl
i=0
while [ "$i" -lt 1000 ]; do
    printf 'let int global_%s = %s;\n' "$i" "$i" >> build/many-globals.yl
    i=$((i + 1))
done
printf 'function main() -> int { return 0; }\n' >> build/many-globals.yl
./build/ylang check build/many-globals.yl >/dev/null

# Refuse attempts to overwrite an input file through output commands.
cat > build/same-path.yl <<'EOF'
function main() -> int {
    return 0;
}
EOF
cp build/same-path.yl build/same-path.before
if ./build/ylang emit-c build/same-path.yl -o build/same-path.yl > build/same-path-emit.out 2>&1; then
    echo "FAIL: emit-c overwrote its input file" >&2
    exit 1
fi
cmp build/same-path.yl build/same-path.before
if ./build/ylang fix build/same-path.yl -o build/same-path.yl > build/same-path-fix.out 2>&1; then
    echo "FAIL: fix overwrote its input file" >&2
    exit 1
fi
cmp build/same-path.yl build/same-path.before

# Array parameters pass a checked pointer and length; length() works in callers and callees.
./build/ylang check examples/array-functions.yl >/dev/null
./build/ylang build examples/array-functions.yl -o build/test-array-functions >/dev/null
./build/test-array-functions > build/array-functions.out
diff -u tests/expected-array-functions.txt build/array-functions.out
if ./build/ylang check tests/array-param-type-error.yl > build/array-param-type-error.out 2>&1; then
    echo "FAIL: scalar passed to array parameter" >&2
    exit 1
fi
grep -q 'This parameter expects an array argument' build/array-param-type-error.out

# Numeric literal forms and multiline comments.
cat > build/literals-comments.yl <<'EOF'
/* Block comments may
   span multiple lines. */
function main() -> int {
    let int hex = 0xFF;
    let float scientific = 1e3;
    let float tiny = 2.5e-4;
    print(hex, scientific, tiny);
    return 0;
}
EOF
./build/ylang check build/literals-comments.yl >/dev/null
./build/ylang build build/literals-comments.yl -o build/test-literals-comments >/dev/null
./build/test-literals-comments > build/literals-comments.out
grep -q '255 1000 0.00025' build/literals-comments.out
cat > build/unterminated-comment.yl <<'EOF'
function main() -> int {
    /* never closed
    return 0;
}
EOF
if ./build/ylang check build/unterminated-comment.yl > build/unterminated-comment.out 2>&1; then
    echo "FAIL: unterminated block comment was accepted" >&2
    exit 1
fi
grep -q 'Unterminated block comment' build/unterminated-comment.out

# Compound addition and postfix increment.
cat > build/compound-operators.yl <<'EOF'
function main() -> int {
    let mut int count = 2;
    count += 3;
    count++;
    print(count);
    let mut float ratio = 1.5;
    ratio += 0.5;
    print(ratio);
    return 0;
}
EOF
./build/ylang check build/compound-operators.yl >/dev/null
./build/ylang build build/compound-operators.yl -o build/test-compound-operators >/dev/null
./build/test-compound-operators > build/compound-operators.out
grep -q '^6$' build/compound-operators.out
grep -q '^2$' build/compound-operators.out


# Multi-file imports resolve relative to the importing source file.
mkdir -p build/imports
cat > build/imports/suffix.yl <<'EOF'
let const string suffix_prefix = "-";
function make_suffix() -> string {
    return string.concat(suffix_prefix, "YLang");
}
function private_helper() -> string {
    return "suffix-private";
}
EOF
cat > build/imports/data.yl <<'EOF'
from "./suffix.yl" import make_suffix;
let const string system_prefix = "module";
function system_data() -> string {
    return string.concat(private_helper(), make_suffix());
}
function private_helper() -> string {
    return "data-private";
}
let mut int imported_counter = 4;
function bump_counter(int amount) -> int {
    imported_counter += amount;
    return imported_counter;
}
EOF
cat > build/imports/main.yl <<'EOF'
from "./data.yl" import system_data(), system_prefix, imported_counter, bump_counter;
function m1_private_helper() -> string {
    return "root-collision-test";
}
function main() -> int {
    print(system_data(), system_prefix);
    print(m1_private_helper());
    print(bump_counter(3), imported_counter);
    return 0;
}
EOF
./build/ylang check build/imports/main.yl >/dev/null
./build/ylang build build/imports/main.yl -o build/test-module-imports >/dev/null
./build/test-module-imports > build/module-imports.out
printf 'data-private-YLang module\nroot-collision-test\n7 7\n' > build/module-imports.expected
diff -u build/module-imports.expected build/module-imports.out

# Semantic diagnostics inside an imported module must point at that module's file and line.
cat > build/imports/diagnostic-module.yl <<'EOF'
function imported_value() -> int {
    let int result = true;
    return result;
}
EOF
cat > build/imports/diagnostic-main.yl <<'EOF'
from "./diagnostic-module.yl" import imported_value;
function main() -> int {
    return imported_value();
}
EOF
if ./build/ylang check build/imports/diagnostic-main.yl > build/imports/diagnostic-attribution.out 2>&1; then
    echo "FAIL: a type error in an imported module was accepted" >&2
    exit 1
fi
grep -q 'E2001' build/imports/diagnostic-attribution.out
grep -Fq 'diagnostic-module.yl:2:' build/imports/diagnostic-attribution.out
if grep -Fq 'diagnostic-main.yl:2:' build/imports/diagnostic-attribution.out; then
    echo "FAIL: imported-module type error was attributed to the root file" >&2
    exit 1
fi


# Names from a module remain private unless imported.
cat > build/imports/private-name.yl <<'EOF'
from "./data.yl" import system_data;
function main() -> int {
    print(private_helper());
    return 0;
}
EOF
if ./build/ylang check build/imports/private-name.yl > build/imports/private-name.out 2>&1; then
    echo "FAIL: an unimported module-private function was visible" >&2
    exit 1
fi
grep -q 'Call to an unknown function' build/imports/private-name.out

# Missing imported names and import cycles must produce diagnostics.
cat > build/imports/missing-name.yl <<'EOF'
from "./data.yl" import does_not_exist;
function main() -> int { return 0; }
EOF
if ./build/ylang check build/imports/missing-name.yl > build/imports/missing-name.out 2>&1; then
    echo "FAIL: an unknown imported symbol was accepted" >&2
    exit 1
fi
grep -q 'E1024' build/imports/missing-name.out

cat > build/imports/duplicate-import.yl <<'EOF'
from "./data.yl" import system_data;
from "./suffix.yl" import system_data;
function main() -> int { return 0; }
EOF
if ./build/ylang check build/imports/duplicate-import.yl > build/imports/duplicate-import.out 2>&1; then
    echo "FAIL: the same imported name was accepted twice" >&2
    exit 1
fi
grep -q 'E1025' build/imports/duplicate-import.out

cat > build/imports/missing-file.yl <<'EOF'
from "./not-here.yl" import missing;
function main() -> int { return 0; }
EOF
if ./build/ylang check build/imports/missing-file.yl > build/imports/missing-file.out 2>&1; then
    echo "FAIL: a missing imported file was accepted" >&2
    exit 1
fi
grep -q 'E1022' build/imports/missing-file.out

cat > build/imports/contains-main.yl <<'EOF'
function main() -> int { return 0; }
function helper() -> int { return 1; }
EOF
cat > build/imports/import-main.yl <<'EOF'
from "./contains-main.yl" import helper;
function main() -> int { return helper(); }
EOF
if ./build/ylang check build/imports/import-main.yl > build/imports/import-main.out 2>&1; then
    echo "FAIL: imported module entry point was accepted" >&2
    exit 1
fi
grep -q 'E1026' build/imports/import-main.out

cat > build/imports/cycle-a.yl <<'EOF'
from "./cycle-b.yl" import cycle_b;
function cycle_a() -> int { return 1; }
function main() -> int { return cycle_b(); }
EOF
cat > build/imports/cycle-b.yl <<'EOF'
from "./cycle-a.yl" import cycle_a;
function cycle_b() -> int { return cycle_a(); }
EOF
if ./build/ylang check build/imports/cycle-a.yl > build/imports/cycle.out 2>&1; then
    echo "FAIL: a circular module import was accepted" >&2
    exit 1
fi
grep -q 'E1023' build/imports/cycle.out

# Repeated imports of one canonical file should reuse the module and bind different names.
cat > build/imports/reusable.yl <<'EOF'
let mut int reusable_counter = 3;
function reusable_one() -> int { return 11; }
function reusable_two() -> int { return 22; }
function increment_reusable(int amount) -> int {
    reusable_counter += amount;
    return reusable_counter;
}
EOF
cat > build/imports/repeated.yl <<'EOF'
from "./reusable.yl" import reusable_one;
from "./reusable.yl" import reusable_two, reusable_counter, increment_reusable;
function main() -> int {
    print(reusable_one(), reusable_two());
    print(reusable_counter);
    print(increment_reusable(4));
    return 0;
}
EOF
./build/ylang build build/imports/repeated.yl -o build/test-repeated-imports >/dev/null
./build/test-repeated-imports > build/repeated-imports.out
printf '11 22\n3\n7\n' > build/repeated-imports.expected
diff -u build/repeated-imports.expected build/repeated-imports.out

# Selective import aliases keep the source name separate from the local binding.
cat > build/imports/alias-import.yl <<'EOF'
from "./reusable.yl" import reusable_one as answer, reusable_counter as counter;
function main() -> int {
    print(answer());
    print(counter);
    return 0;
}
EOF
./build/ylang build build/imports/alias-import.yl -o build/test-alias-import >/dev/null
./build/test-alias-import > build/alias-import.out
printf '11\n3\n' > build/alias-import.expected
diff -u build/alias-import.expected build/alias-import.out

cat > build/imports/alias-original-hidden.yl <<'EOF'
from "./reusable.yl" import reusable_one as answer;
function main() -> int { return reusable_one(); }
EOF
if ./build/ylang check build/imports/alias-original-hidden.yl > build/alias-original-hidden.out 2>&1; then
    echo "FAIL: the original source name remained visible after aliasing" >&2
    exit 1
fi
grep -Fq 'Call to an unknown function' build/alias-original-hidden.out

cat > build/imports/duplicate-alias.yl <<'EOF'
from "./reusable.yl" import reusable_one as selected;
from "./reusable.yl" import reusable_two as selected;
function main() -> int { return 0; }
EOF
if ./build/ylang check build/imports/duplicate-alias.yl > build/duplicate-alias.out 2>&1; then
    echo "FAIL: duplicate selective-import aliases were accepted" >&2
    exit 1
fi
grep -Fq 'E1025' build/duplicate-alias.out

cat > build/imports/alias-local-collision.yl <<'EOF'
from "./reusable.yl" import reusable_one as selected;
function selected() -> int { return 99; }
function main() -> int { return 0; }
EOF
if ./build/ylang check build/imports/alias-local-collision.yl > build/alias-local-collision.out 2>&1; then
    echo "FAIL: an import alias colliding with a local declaration was accepted" >&2
    exit 1
fi
grep -Fq 'E1025' build/alias-local-collision.out

# Whole-module imports support local paths, explicit aliases, and inferred basenames.
cat > build/imports/module-alias.yl <<'EOF'
import "./reusable.yl" as helpers;
import "./reusable.yl";
function main() -> int {
    print(helpers.reusable_one());
    print(reusable.reusable_two());
    return 0;
}
EOF
./build/ylang build build/imports/module-alias.yl -o build/test-module-alias >/dev/null
./build/test-module-alias > build/module-alias.out
printf '11\n22\n' > build/module-alias.expected
diff -u build/module-alias.expected build/module-alias.out

# Standard-library imports resolve with an empty YLANG_PATH.
cat > build/imports/std-selective.yl <<'EOF'
from std.math import sqrt as root;
from std.string import length as text_length, upper as uppercase;
import std.math as maths;
function main() -> int {
    print(root(25.0));
    print(maths.sqrt(81.0));
    print(text_length("ylang"), uppercase("ylang"));
    return 0;
}
EOF
YLANG_PATH= ./build/ylang build build/imports/std-selective.yl -o build/test-std-selective >/dev/null
./build/test-std-selective > build/std-selective.out
grep -Fqx '5' build/std-selective.out
grep -Fqx '9' build/std-selective.out
grep -Fqx '5 YLANG' build/std-selective.out

cat > build/imports/std-default-alias.yl <<'EOF'
import std.math;
function main() -> int {
    print(math.sqrt(49.0));
    return 0;
}
EOF
YLANG_PATH= ./build/ylang build build/imports/std-default-alias.yl -o build/test-std-default-alias >/dev/null
./build/test-std-default-alias > build/std-default-alias.out
grep -Fqx '7' build/std-default-alias.out

cat > build/imports/std-io-json.yl <<'EOF'
from std.json import valid as json_valid;
from std.path import basename as path_basename;
function main() -> int {
    print(json_valid("{}"));
    print(path_basename("folder/file.txt"));
    return 0;
}
EOF
YLANG_PATH= ./build/ylang build build/imports/std-io-json.yl -o build/test-std-io-json >/dev/null
./build/test-std-io-json > build/std-io-json.out
grep -Fqx 'true' build/std-io-json.out
grep -Fqx 'file.txt' build/std-io-json.out

cat > build/imports/std-io.yl <<'EOF'
from std.io import write_file as save_text, read_file as load_text;
function main() -> int {
    print(save_text("build/std-io-file.txt", "direct-io"));
    print(load_text("build/std-io-file.txt"));
    return 0;
}
EOF
YLANG_PATH= ./build/ylang build build/imports/std-io.yl -o build/test-std-io >/dev/null
./build/test-std-io > build/std-io.out
grep -Fqx 'true' build/std-io.out
grep -Fqx 'direct-io' build/std-io.out

printf 'ABC' > build/std-binary-input.bin
cat > build/imports/std-binary.yl <<'EOF'
from std.binary import size as file_size, read_u8;
function main() -> int {
    print(file_size("build/std-binary-input.bin"));
    print(read_u8("build/std-binary-input.bin", 1));
    return 0;
}
EOF
YLANG_PATH= ./build/ylang build build/imports/std-binary.yl -o build/test-std-binary >/dev/null
./build/test-std-binary > build/std-binary.out
grep -Fqx '3' build/std-binary.out
grep -Fqx '66' build/std-binary.out

cat > build/imports/std-filesystem.yl <<'EOF'
from std.fs import write_text as save_text, read_text as load_text;
function main() -> int {
    print(save_text("build/std-fs-file.txt", "works"));
    print(load_text("build/std-fs-file.txt"));
    return 0;
}
EOF
YLANG_PATH= ./build/ylang build build/imports/std-filesystem.yl -o build/test-std-filesystem >/dev/null
./build/test-std-filesystem > build/std-filesystem.out
grep -Fqx 'true' build/std-filesystem.out
grep -Fqx 'works' build/std-filesystem.out

# Check optional modules without performing I/O, network, GUI, or audio side effects.
cat > build/imports/std-tui-image.yl <<'EOF'
import std.tui as terminal_ui;
from std.image import open as open_image;
function main() -> int { return 0; }
EOF
YLANG_PATH= ./build/ylang check build/imports/std-tui-image.yl >/dev/null

cat > build/imports/std-optional-runtimes.yl <<'EOF'
from std.gui import init as gui_init;
from std.voice import init as voice_init;
function main() -> int { return 0; }
EOF
YLANG_PATH= ./build/ylang check build/imports/std-optional-runtimes.yl >/dev/null

# Every top-level standard-library module must resolve through the installed
# std namespace with an explicitly empty YLANG_PATH. Optional GUI/audio modules
# are check-only here so this audit does not require optional runtime libraries.
for std_module_path in stdlib/*.yl; do
    std_module_name=${std_module_path##*/}
    std_module_name=${std_module_name%.yl}
    cat > "build/imports/std-all-${std_module_name}.yl" <<EOF
import std.${std_module_name};
fn int main() { return 0; }
EOF
    YLANG_PATH= ./build/ylang check "build/imports/std-all-${std_module_name}.yl" >/dev/null
done

cat > build/imports/std-http-env-terminal-game2d.yl <<'EOF'
import std.http;
import std.env;
import std.terminal;
import std.game2d as game2d;
function main() -> int { return 0; }
EOF
YLANG_PATH= ./build/ylang check build/imports/std-http-env-terminal-game2d.yl >/dev/null

# Quoted import paths must preserve spaces in filenames.
cat > "build/imports/string tools.yl" <<'EOF'
function spaced_import() -> string { return "path with spaces"; }
EOF
cat > build/imports/spaced-path.yl <<'EOF'
from "./string tools.yl" import spaced_import();
function main() -> int {
    print(spaced_import());
    return 0;
}
EOF
./build/ylang build build/imports/spaced-path.yl -o build/test-spaced-import >/dev/null
./build/test-spaced-import > build/spaced-import.out
printf 'path with spaces\n' > build/spaced-import.expected
diff -u build/spaced-import.expected build/spaced-import.out

# Dotted filenames and YLANG_PATH support reusable local libraries.
cat > build/imports/dotted-path.yl <<'EOF'
from reusable.yl import reusable_one;
function main() -> int {
    print(reusable_one());
    return 0;
}
EOF
./build/ylang build build/imports/dotted-path.yl -o build/test-dotted-import >/dev/null
./build/test-dotted-import > build/dotted-import.out
printf '11\n' > build/dotted-import.expected
diff -u build/dotted-import.expected build/dotted-import.out

mkdir -p build/imports/library
cat > build/imports/library/mathlib.yl <<'EOF'
function library_value() -> int { return 314; }
EOF
cat > build/imports/library-main.yl <<'EOF'
from mathlib.yl import library_value;
function main() -> int {
    print(library_value());
    return 0;
}
EOF
YLANG_PATH=build/imports/library ./build/ylang build build/imports/library-main.yl -o build/test-library-import >/dev/null
./build/test-library-import > build/library-import.out
printf '314\n' > build/library-import.expected
diff -u build/library-import.expected build/library-import.out

# Game2D input/timing wrappers compile through the imported optional GUI API.
YLANG_PATH=stdlib ./build/ylang check examples/game2d.yl >/dev/null
YLANG_PATH=stdlib ./build/ylang emit-c examples/game2d.yl -o build/game2d-generated.c >/dev/null
grep -q 'ylgui_api_key_down' build/game2d-generated.c
grep -q 'ylgui_api_mouse_button_down' build/game2d-generated.c
grep -q 'ylgui_api_ticks_ms' build/game2d-generated.c

# The playable Dodge sample must parse and generate the required GUI/collision calls.
YLANG_PATH=stdlib ./build/ylang check examples/games/dodge.yl >/dev/null
YLANG_PATH=stdlib ./build/ylang emit-c examples/games/dodge.yl -o build/dodge-generated.c >/dev/null
grep -q 'ylgui_api_draw_rect' build/dodge-generated.c
grep -q 'game2d_rects_overlap' build/dodge-generated.c

cat > build/gui-key-type-error.yl <<'EOF'
function main() -> int {
    gui.key_down(123);
    return 0;
}
EOF
if ./build/ylang check build/gui-key-type-error.yl > build/gui-key-type-error.out 2>&1; then
    echo "FAIL: gui.key_down accepted a non-string key name" >&2
    exit 1
fi
grep -q 'E2090' build/gui-key-type-error.out

# GUI namespace checking must not require SDL2; type errors are caught before build.
./build/ylang check examples/gui.yl >/dev/null
./build/ylang emit-c examples/gui.yl -o build/gui-generated.c >/dev/null
grep -q 'ylgui_api_draw_rect' build/gui-generated.c
grep -q 'ylgui_api_draw_line' build/gui-generated.c
grep -q 'ylgui_api_draw_outline_rect' build/gui-generated.c
grep -q 'ylgui_api_draw_point' build/gui-generated.c
grep -q 'ylgui_api_draw_circle' build/gui-generated.c
grep -q 'ylgui_api_fill_circle' build/gui-generated.c
if ./build/ylang check tests/gui-type-error.yl > build/gui-type-error.out 2>&1; then
    echo "FAIL: GUI accepted a string for an integer color channel" >&2
    exit 1
fi
grep -q 'E2090' build/gui-type-error.out

# Build the SDL2-backed GUI integration only where its development package exists.
if command -v pkg-config >/dev/null 2>&1 && pkg-config --exists sdl2; then
    ./build/ylang build tests/gui-smoke.yl -o build/test-gui >/dev/null
    if [ "$(uname -s)" = "Linux" ]; then
        SDL_VIDEODRIVER=dummy ./build/test-gui
    else
        echo "SKIP: GUI runtime smoke test needs a display; SDL2 compile/type checks already ran."
    fi
else
    echo "SKIP: SDL2 integration test (install SDL2 development files and pkg-config to enable)." >&2
fi


# Explicit string moves transfer the binding statically and permit reinitialization.
./build/ylang build tests/move-string.yl -o build/test-move-string >/dev/null
./build/test-move-string > build/move-string.out
printf 'YLang newvalue\n' > build/move-string.expected
diff -u build/move-string.expected build/move-string.out

# A moved binding must be rejected on later use, before code generation.
if ./build/ylang check tests/move-after-use.yl > build/move-after-use.out 2>&1; then
    echo "FAIL: YLang accepted use after move" >&2
    exit 1
fi
grep -q 'E2110' build/move-after-use.out

# Move state is path-sensitive within mutually exclusive branches.
./build/ylang build tests/move-branch-alternatives.yl -o build/test-move-branch-alternatives >/dev/null
./build/test-move-branch-alternatives > build/move-branch-alternatives.out
printf 'YLang\n' > build/move-branch-alternatives.expected
diff -u build/move-branch-alternatives.expected build/move-branch-alternatives.out

# A move on only one path makes the source unavailable after the control-flow join.
if ./build/ylang check tests/move-branch-join.yl > build/move-branch-join.out 2>&1; then
    echo "FAIL: YLang accepted use after move at a branch join" >&2
    exit 1
fi
grep -q 'E2110' build/move-branch-join.out

# A move in a loop may execute, so the source is unavailable after the loop.
if ./build/ylang check tests/move-loop-join.yl > build/move-loop-join.out 2>&1; then
    echo "FAIL: YLang accepted use after a possible loop move" >&2
    exit 1
fi
grep -q 'E2110' build/move-loop-join.out

# Exhaustive match arms must each start from the same incoming ownership state.
./build/ylang build tests/move-match-alternatives.yl -o build/test-move-match-alternatives >/dev/null
./build/test-move-match-alternatives > build/move-match-alternatives.out
printf 'YLang\n' > build/move-match-alternatives.expected
diff -u build/move-match-alternatives.expected build/move-match-alternatives.out

# A binding moved before match is initialized again when every arm reassigns it.
./build/ylang build tests/move-match-reinitialize.yl -o build/test-move-match-reinitialize >/dev/null
./build/test-move-match-reinitialize > build/move-match-reinitialize.out
printf 'oldvalue newvalue\n' > build/move-match-reinitialize.expected
diff -u build/move-match-reinitialize.expected build/move-match-reinitialize.out

# A move in any exhaustive match arm makes the source unavailable after the join.
if ./build/ylang check tests/move-match-join.yl > build/move-match-join.out 2>&1; then
    echo "FAIL: YLang accepted use after a possible match-arm move" >&2
    exit 1
fi
grep -q 'E2110' build/move-match-join.out

# A self-move assignment would invalidate its target and is rejected.
if ./build/ylang check tests/move-self-assignment.yl > build/move-self-assignment.out 2>&1; then
    echo "FAIL: YLang accepted self-move assignment" >&2
    exit 1
fi
grep -q 'E2114' build/move-self-assignment.out

# Invalid move operations must have targeted diagnostics.
if ./build/ylang check tests/move-rejections.yl > build/move-rejections.out 2>&1; then
    echo "FAIL: YLang accepted unsupported move operations" >&2
    exit 1
fi
grep -q 'E2111' build/move-rejections.out
grep -q 'E2112' build/move-rejections.out
grep -q 'E2113' build/move-rejections.out

# The ownership primitive does not reserve the name of an existing user function.
./build/ylang build tests/move-name-collision.yl -o build/test-move-name-collision >/dev/null
test "$(./build/test-move-name-collision)" = "42"

# borrowed_string is a read-only, parameter-only view and does not steal its owner.
./build/ylang build tests/borrowed-string.yl -o build/test-borrowed-string >/dev/null
YLANG_MEMORY_STATS=1 ./build/test-borrowed-string > build/borrowed-string.stdout 2> build/borrowed-string.stderr
printf 'Borrowed\n8\nBorrowed Borrowed\n' > build/borrowed-string.expected
diff -u build/borrowed-string.expected build/borrowed-string.stdout
grep -Eq 'YLang memory stats: tracked_allocations=0 tracked_bytes=0' build/borrowed-string.stderr

if ./build/ylang check tests/borrowed-string-move.yl > build/borrowed-string-move.out 2>&1; then
    echo "FAIL: YLang allowed move() on a borrowed_string parameter" >&2
    exit 1
fi
grep -q 'E2112' build/borrowed-string-move.out

if ./build/ylang check tests/borrowed-string-array.yl > build/borrowed-string-array.out 2>&1; then
    echo "FAIL: YLang accepted an array of borrowed_string parameters" >&2
    exit 1
fi
grep -q 'E2120' build/borrowed-string-array.out

# A borrowed value cannot be forwarded to a legacy parameter that may retain it.
if ./build/ylang check tests/borrowed-string-escape.yl > build/borrowed-string-escape.out 2>&1; then
    echo "FAIL: YLang allowed borrowed_string to escape through a legacy string parameter" >&2
    exit 1
fi
grep -q 'E2042' build/borrowed-string-escape.out

# Owned values require an explicit borrowed_string parameter when passing a non-owning view.
if ./build/ylang check tests/owned-string-legacy-parameter.yl > build/owned-string-legacy-parameter.out 2>&1; then
    echo "FAIL: YLang accepted owned_string for a legacy string parameter" >&2
    exit 1
fi
grep -q 'E2042' build/owned-string-legacy-parameter.out

if ./build/ylang check tests/borrowed-string-mutate.yl > build/borrowed-string-mutate.out 2>&1; then
    echo "FAIL: YLang allowed mutation of a borrowed_string parameter" >&2
    exit 1
fi
grep -q 'E2022' build/borrowed-string-mutate.out

for fixture in borrowed-string-local borrowed-string-return; do
    if ./build/ylang check "tests/$fixture.yl" > "build/$fixture.out" 2>&1; then
        echo "FAIL: YLang accepted unsupported borrowed_string form in $fixture" >&2
        exit 1
    fi
    grep -q 'E2120' "build/$fixture.out"
done

if ./build/ylang check tests/borrowed-string-temporary.yl > build/borrowed-string-temporary.out 2>&1; then
    echo "FAIL: YLang accepted a temporary owned string as a borrowed argument" >&2
    exit 1
fi
grep -q 'E2119' build/borrowed-string-temporary.out

# Owned strings transfer ownership explicitly and are released at scope exit.
./build/ylang build tests/owned-string-basic.yl -o build/test-owned-string >/dev/null
YLANG_MEMORY_STATS=1 ./build/test-owned-string > build/owned-string.stdout 2> build/owned-string.stderr
printf 'alpha alphabeta\nALPHABETA\nalpha\nALPHA\nlocal\ntemporary argument\n' > build/owned-string.expected
diff -u build/owned-string.expected build/owned-string.stdout
grep -Eq 'YLang memory stats: tracked_allocations=0 tracked_bytes=0' build/owned-string.stderr

if ./build/ylang check tests/owned-string-after-move.yl > build/owned-string-after-move.out 2>&1; then
    echo "FAIL: YLang accepted use after move for owned_string" >&2
    exit 1
fi
grep -q 'E2110' build/owned-string-after-move.out

if ./build/ylang check tests/owned-string-lost-temporary.yl > build/owned-string-lost-temporary.out 2>&1; then
    echo "FAIL: YLang accepted a dropped owned_string temporary inside a comparison" >&2
    exit 1
fi
grep -q 'E2119' build/owned-string-lost-temporary.out

# Copying an owned string requires an explicit clone or move.
if ./build/ylang check tests/owned-string-copy.yl > build/owned-string-copy.out 2>&1; then
    echo "FAIL: YLang accepted an implicit owned_string copy" >&2
    exit 1
fi
grep -q 'E2115' build/owned-string-copy.out

if ./build/ylang check tests/owned-string-return-copy.yl > build/owned-string-return-copy.out 2>&1; then
    echo "FAIL: YLang accepted returning an owned_string without move" >&2
    exit 1
fi
grep -q 'E2116' build/owned-string-return-copy.out

# Global owning storage remains rejected because module init/shutdown glue is not implemented.
if ./build/ylang check tests/owned-string-global.yl > build/owned-string-global.out 2>&1; then
    echo "FAIL: YLang accepted global owned storage" >&2
    exit 1
fi
grep -q 'E2118' build/owned-string-global.out

# Owning fields and nested owning structs transfer and drop recursively.
./build/ylang build tests/owned-string-struct-field.yl -o build/test-owned-string-struct-field >/dev/null
YLANG_MEMORY_STATS=1 ./build/test-owned-string-struct-field > build/owned-string-struct-field.stdout 2> build/owned-string-struct-field.stderr
printf '10 11\n7 6 3\n7 6 3\n' > build/owned-string-struct-field.expected
diff -u build/owned-string-struct-field.expected build/owned-string-struct-field.stdout
grep -Eq 'YLang memory stats: tracked_allocations=0 tracked_bytes=0' build/owned-string-struct-field.stderr

cat > build/owned-string-struct-copy.yl <<'EOF'
struct Owner { owned_string value; }
function main() -> int {
    let Owner first = Owner(string.own("one"));
    let Owner second = first;
    print(second.value);
    return 0;
}
EOF
if ./build/ylang check build/owned-string-struct-copy.yl > build/owned-string-struct-copy.out 2>&1; then
    echo "FAIL: YLang accepted an owning struct copy" >&2
    exit 1
fi
grep -q 'E2115' build/owned-string-struct-copy.out

cat > build/owned-string-struct-param-copy.yl <<'EOF'
struct Owner { owned_string value; }
function consume(Owner value) -> int {
    print(value.value);
    return 0;
}
function main() -> int {
    let Owner first = Owner(string.own("one"));
    consume(first);
    return 0;
}
EOF
if ./build/ylang check build/owned-string-struct-param-copy.yl > build/owned-string-struct-param-copy.out 2>&1; then
    echo "FAIL: YLang accepted an owning struct parameter copy" >&2
    exit 1
fi
grep -q 'E2115' build/owned-string-struct-param-copy.out

cat > build/owned-string-struct-return-copy.yl <<'EOF'
struct Owner { owned_string value; }
function bad_return(Owner value) -> Owner {
    return value;
}
function main() -> int {
    let Owner first = Owner(string.own("one"));
    let Owner second = bad_return(move(first));
    print(second.value);
    return 0;
}
EOF
if ./build/ylang check build/owned-string-struct-return-copy.yl > build/owned-string-struct-return-copy.out 2>&1; then
    echo "FAIL: YLang accepted returning an owning struct by copy" >&2
    exit 1
fi
grep -q 'E2116' build/owned-string-struct-return-copy.out

cat > build/owned-string-struct-borrow-copy.yl <<'EOF'
struct Owner { owned_string value; }
function main() -> int {
    let Owner first = Owner(string.own("one"));
    let owned_string second = first.value;
    print(second);
    return 0;
}
EOF
if ./build/ylang check build/owned-string-struct-borrow-copy.yl > build/owned-string-struct-borrow-copy.out 2>&1; then
    echo "FAIL: YLang accepted copying a borrowed struct field" >&2
    exit 1
fi
grep -q 'E2210' build/owned-string-struct-borrow-copy.out

cat > build/owned-string-struct-whole-assignment.yl <<'EOF'
struct Owner { owned_string value; }
function main() -> int {
    let mut Owner first = Owner(string.own("one"));
    let Owner second = Owner(string.own("two"));
    first = move(second);
    return 0;
}
EOF
if ./build/ylang check build/owned-string-struct-whole-assignment.yl > build/owned-string-struct-whole-assignment.out 2>&1; then
    echo "FAIL: YLang accepted whole owning struct reassignment" >&2
    exit 1
fi
grep -q 'E2118' build/owned-string-struct-whole-assignment.out

cat > build/owned-string-struct-array.yl <<'EOF'
struct Owner { owned_string value; }
function main() -> int {
    let Owner values[] = [Owner(string.own("one"))];
    return 0;
}
EOF
if ./build/ylang check build/owned-string-struct-array.yl > build/owned-string-struct-array.out 2>&1; then
    echo "FAIL: YLang accepted an array of owning structs" >&2
    exit 1
fi
grep -q 'E2118' build/owned-string-struct-array.out

# Fixed-size local arrays may own fresh values and explicit moves; reads are borrowed.
./build/ylang build tests/owned-string-array.yl -o build/test-owned-string-array >/dev/null
YLANG_MEMORY_STATS=1 ./build/test-owned-string-array > build/owned-string-array.stdout 2> build/owned-string-array.stderr
printf 'first moved third-item\n5\n' > build/owned-string-array.expected
diff -u build/owned-string-array.expected build/owned-string-array.stdout
grep -Eq 'YLang memory stats: tracked_allocations=0 tracked_bytes=0' build/owned-string-array.stderr

for fixture in owned-string-array-copy owned-string-array-owning-argument; do
    if ./build/ylang check "tests/$fixture.yl" > "build/$fixture.out" 2>&1; then
        echo "FAIL: YLang accepted borrowed owned-array data in $fixture" >&2
        exit 1
    fi
    grep -q 'E2210' "build/$fixture.out"
done

if ./build/ylang check tests/owned-string-array-overwrite.yl > build/owned-string-array-overwrite.out 2>&1; then
    echo "FAIL: YLang accepted replacement of an owning array element" >&2
    exit 1
fi
grep -q 'E2118' build/owned-string-array-overwrite.out

# Owned locals and owned parameters must be released on a value-less return.
./build/ylang build tests/owned-string-void-return.yl -o build/test-owned-string-void-return >/dev/null
YLANG_MEMORY_STATS=1 ./build/test-owned-string-void-return > build/owned-string-void-return.stdout 2> build/owned-string-void-return.stderr
printf 'local-return\nparameter-return local-return\n' > build/owned-string-void-return.expected
diff -u build/owned-string-void-return.expected build/owned-string-void-return.stdout
grep -Eq 'YLang memory stats: tracked_allocations=0 tracked_bytes=0' build/owned-string-void-return.stderr

# Branch and match-arm exits release each locally owned value.
./build/ylang build tests/owned-string-control-flow-cleanup.yl -o build/test-owned-string-control-flow-cleanup >/dev/null
YLANG_MEMORY_STATS=1 ./build/test-owned-string-control-flow-cleanup > build/owned-string-control-flow-cleanup.stdout 2> build/owned-string-control-flow-cleanup.stderr
printf 'then-branch\nelse-branch\nfirst-arm\nsecond-arm\n' > build/owned-string-control-flow-cleanup.expected
diff -u build/owned-string-control-flow-cleanup.expected build/owned-string-control-flow-cleanup.stdout
grep -Eq 'YLang memory stats: tracked_allocations=0 tracked_bytes=0' build/owned-string-control-flow-cleanup.stderr

# Early returns clean only active lexical scopes, and transfer the return owner.
./build/ylang build tests/owned-string-early-return.yl -o build/test-owned-string-early-return >/dev/null
YLANG_MEMORY_STATS=1 ./build/test-owned-string-early-return > build/owned-string-early-return.stdout 2> build/owned-string-early-return.stderr
printf 'returned\n' > build/owned-string-early-return.expected
diff -u build/owned-string-early-return.expected build/owned-string-early-return.stdout
grep -Eq 'YLang memory stats: tracked_allocations=0 tracked_bytes=0' build/owned-string-early-return.stderr

# Break and continue release loop-local owners; nested scopes preserve outer owners.
./build/ylang build tests/owned-string-loop-cleanup.yl -o build/test-owned-string-loop-cleanup >/dev/null
YLANG_MEMORY_STATS=1 ./build/test-owned-string-loop-cleanup > build/owned-string-loop-cleanup.stdout 2> build/owned-string-loop-cleanup.stderr
printf 'iteration\ninner\nouter\n' > build/owned-string-loop-cleanup.expected
diff -u build/owned-string-loop-cleanup.expected build/owned-string-loop-cleanup.stdout
grep -Eq 'YLang memory stats: tracked_allocations=0 tracked_bytes=0' build/owned-string-loop-cleanup.stderr

# Replacing an owned value releases the previous allocation, including move assignment.
./build/ylang build tests/owned-string-reassignment.yl -o build/test-owned-string-reassignment >/dev/null
YLANG_MEMORY_STATS=1 ./build/test-owned-string-reassignment > build/owned-string-reassignment.stdout 2> build/owned-string-reassignment.stderr
printf 'second\nsource\n' > build/owned-string-reassignment.expected
diff -u build/owned-string-reassignment.expected build/owned-string-reassignment.stdout
grep -Eq 'YLang memory stats: tracked_allocations=0 tracked_bytes=0' build/owned-string-reassignment.stderr

# A moved owner can be initialized again without reviving the old allocation.
./build/ylang build tests/owned-string-reinitialize-after-move.yl -o build/test-owned-string-reinitialize-after-move >/dev/null
YLANG_MEMORY_STATS=1 ./build/test-owned-string-reinitialize-after-move > build/owned-string-reinitialize-after-move.stdout 2> build/owned-string-reinitialize-after-move.stderr
printf 'old reinitialized\n' > build/owned-string-reinitialize-after-move.expected
diff -u build/owned-string-reinitialize-after-move.expected build/owned-string-reinitialize-after-move.stdout
grep -Eq 'YLang memory stats: tracked_allocations=0 tracked_bytes=0' build/owned-string-reinitialize-after-move.stderr

# Returning branches do not leak moved-state into paths that continue.
./build/ylang build tests/owned-string-returning-branches.yl -o build/test-owned-string-returning-branches >/dev/null
YLANG_MEMORY_STATS=1 ./build/test-owned-string-returning-branches > build/owned-string-returning-branches.stdout 2> build/owned-string-returning-branches.stderr
printf 'no-else\nif-else\nif-else\nelse-return\nelse-return\nfor\nwhile\nmatch\nmatch\n' > build/owned-string-returning-branches.expected
diff -u build/owned-string-returning-branches.expected build/owned-string-returning-branches.stdout
grep -Eq 'YLang memory stats: tracked_allocations=0 tracked_bytes=0' build/owned-string-returning-branches.stderr

# Statements after break are unreachable and cannot revive a moved binding.
if ./build/ylang check tests/owned-string-break-unreachable.yl > build/owned-string-break-unreachable.out 2>&1; then
    echo "FAIL: unreachable code after break revived a moved owned_string" >&2
    exit 1
fi
grep -q 'E2110' build/owned-string-break-unreachable.out

# Statements after continue are unreachable and cannot revive a moved binding.
if ./build/ylang check tests/owned-string-continue-unreachable.yl > build/owned-string-continue-unreachable.out 2>&1; then
    echo "FAIL: unreachable code after continue revived a moved owned_string" >&2
    exit 1
fi
grep -q 'E2110' build/owned-string-continue-unreachable.out

# A conditional continue path must contribute its moved state to the loop exit,
# even when the other branch returns.
if ./build/ylang check tests/owned-string-continue-branch.yl > build/owned-string-continue-branch.out 2>&1; then
    echo "FAIL: conditional continue path lost its moved owned_string state" >&2
    exit 1
fi
grep -q 'E2110' build/owned-string-continue-branch.out

# Opt-in runtime allocation diagnostics: the default program output must stay unchanged.
./build/ylang build tests/memory-stats.yl -o build/test-memory-stats >/dev/null
YLANG_MEMORY_STATS=1 ./build/test-memory-stats > build/memory-stats.stdout 2> build/memory-stats.stderr
printf 'value=42\n' > build/memory-stats.expected
diff -u build/memory-stats.expected build/memory-stats.stdout
grep -Eq 'YLang memory stats: tracked_allocations=[1-9][0-9]* tracked_bytes=[1-9][0-9]*' build/memory-stats.stderr
env -u YLANG_MEMORY_STATS ./build/test-memory-stats > build/memory-stats-default.stdout 2> build/memory-stats-default.stderr
diff -u build/memory-stats.expected build/memory-stats-default.stdout
[ ! -s build/memory-stats-default.stderr ]

# Binary I/O handles arbitrary bytes separately from text strings.
./build/ylang check examples/binary-io.yl >/dev/null
./build/ylang build tests/binary-io.yl -o build/test-binary-io >/dev/null
./build/test-binary-io > build/binary-io.stdout
cat > build/binary-io.expected <<'EOF'
3
0
65
255
-1
0041ff
true
0042ff
false
3
EOF
diff -u build/binary-io.expected build/binary-io.stdout
if ./build/ylang check tests/binary-io-type-error.yl > build/binary-io-type-error.out 2>&1; then
    echo "FAIL: Binary I/O accepted a string where an integer offset was required" >&2
    exit 1
fi
grep -q 'E2133' build/binary-io-type-error.out
# Byte arrays, endian-aware scalars, and streaming file handles.
./build/ylang check tests/binary-io-extended.yl >/dev/null
./build/ylang build tests/binary-io-extended.yl -o build/test-binary-io-extended >/dev/null
./build/test-binary-io-extended > build/binary-io-extended.stdout
cat > build/binary-io-extended.expected <<'EOF'
1498169678
1312902233
594c414e3412
4
89
76
4
EOF
diff -u build/binary-io-extended.expected build/binary-io-extended.stdout
if ./build/ylang check tests/binary-io-buffer-type-error.yl > build/binary-io-buffer-type-error.out 2>&1; then
    echo "FAIL: Binary I/O accepted an int array as a byte buffer" >&2
    exit 1
fi
grep -q 'E2135' build/binary-io-buffer-type-error.out
./build/ylang build tests/binary-byte-range-error.yl -o build/test-binary-byte-range-error >/dev/null
if ./build/test-binary-byte-range-error > build/binary-byte-range-error.out 2>&1; then
    echo "FAIL: byte(256) did not reject an out-of-range value" >&2
    exit 1
fi
grep -q 'outside the range 0..255' build/binary-byte-range-error.out



# Byte arrays, direct buffer transfers, explicit endian helpers, and stream lifecycle.
./build/ylang check tests/binary-io-advanced.yl >/dev/null
./build/ylang build tests/binary-io-advanced.yl -o build/test-binary-io-advanced >/dev/null
./build/test-binary-io-advanced > build/binary-io-advanced.stdout
cat > build/binary-io-advanced.expected <<'EOF'
4
4
65
0
255
52
true
16909060
67305985
true
4660
13330
true
72623859790382856
578437695752307201
true
4
true
4
0
255
true
EOF
diff -u build/binary-io-advanced.expected build/binary-io-advanced.stdout

# Growable byte buffers, resizing, bounds checks, and file load/save.
./build/ylang check tests/binary-buffer-dynamic.yl >/dev/null
./build/ylang build tests/binary-buffer-dynamic.yl -o build/test-binary-buffer-dynamic >/dev/null
./build/test-binary-buffer-dynamic > build/binary-buffer-dynamic.stdout
cat > build/binary-buffer-dynamic.expected <<'EOF'
true
0
2
true
true
true
3
4
255
true
true
5
8
0
5
5
true
2
67
true
68
2
true
1
67
true
true
true
-1
false
3
67
255
0
true
0
true
true
-1
-1
-1
false
false
EOF
diff -u build/binary-buffer-dynamic.expected build/binary-buffer-dynamic.stdout
# Binary buffer append supports chunked streaming downloads without text conversion.
rm -f build/buffer-append.bin
./build/ylang check tests/binary-buffer-append.yl >/dev/null
./build/ylang build tests/binary-buffer-append.yl -o build/test-binary-buffer-append >/dev/null
./build/test-binary-buffer-append > build/binary-buffer-append.stdout
printf '2\n2\n4\n' > build/binary-buffer-append.expected
diff -u build/binary-buffer-append.expected build/binary-buffer-append.stdout


# Native std.json parser, validation, object/array access, escaping and errors.
./build/ylang check tests/json.yl >/dev/null
./build/ylang build tests/json.yl -o build/test-json >/dev/null
./build/test-json > build/json.stdout
diff -u tests/expected-json.txt build/json.stdout
./build/ylang check examples/json-builders.yl >/dev/null
./build/ylang build examples/json-builders.yl -o build/test-json-builders >/dev/null
./build/test-json-builders > build/json-builders.stdout
diff -u tests/expected-json-builders.txt build/json-builders.stdout
if ./build/ylang check tests/json-type-error.yl > build/json-type-error.out 2>&1; then
    echo "FAIL: std.json accepted a non-string JSON document" >&2
    exit 1
fi
grep -q 'JSON argument type mismatch' build/json-type-error.out
if ./build/ylang check tests/json-builder-type-error.yl > build/json-builder-type-error.out 2>&1; then
    echo "FAIL: json.set accepted a non-string third argument" >&2
    exit 1
fi
grep -q 'Argument 3 of json.set expects string' build/json-builder-type-error.out

# JSON parser and builders enforce a 128-container nesting limit, including
# the combined result produced by adding a nested value to a container.
python3 - <<'PY'
from pathlib import Path

nested_128 = "[" * 128 + "0" + "]" * 128
nested_129 = "[" * 129 + "0" + "]" * 129
source = "\n".join([
    "function main() -> int {",
    f'    let owned_string valid = json.parse("{nested_128}");',
    "    print(string.length(valid) > 0);",
    f'    let owned_string invalid = json.parse("{nested_129}");',
    "    print(string.length(invalid) == 0);",
    '    print(string.contains(json.last_error(), "128-level"));',
    '    let owned_string overflow = json.push("[]", valid);',
    "    print(string.length(overflow) == 0);",
    '    print(string.contains(json.last_error(), "128-level"));',
    "    return 0;",
    "}",
    "",
])
Path("build/json-depth.yl").write_text(source, encoding="utf-8")
PY
./build/ylang check build/json-depth.yl >/dev/null
./build/ylang build build/json-depth.yl -o build/test-json-depth >/dev/null
./build/test-json-depth > build/json-depth.stdout
diff -u tests/expected-json-depth.txt build/json-depth.stdout

# JSON output may reach 16 MiB, but builders must reject a result above it.
mkdir -p build/json-output-limit
./build/ylang check tests/json-output-limit.yl >/dev/null
./build/ylang build tests/json-output-limit.yl -o build/test-json-output-limit >/dev/null
python3 - <<'PY'
from pathlib import Path
limit = 16 * 1024 * 1024
# json.set adds exactly six bytes around the raw value: {"x": ... }.
Path("build/json-output-limit/value.json").write_bytes(b'"' + b'a' * (limit - 8) + b'"')
PY
./build/test-json-output-limit > build/json-output-limit/exact.out
grep -Fxq 'true' build/json-output-limit/exact.out
python3 - <<'PY'
from pathlib import Path
limit = 16 * 1024 * 1024
Path("build/json-output-limit/value.json").write_bytes(b'"' + b'a' * (limit - 3) + b'"')
PY
if ./build/test-json-output-limit > build/json-output-limit/overflow.out 2>&1; then
    echo "FAIL: JSON builder accepted output larger than 16 MiB" >&2
    exit 1
fi
grep -q 'JSON output exceeds the 16 MiB limit' build/json-output-limit/overflow.out

# json.escape must enforce the same exact 16 MiB generated-output boundary.
mkdir -p build/json-escape-limit
./build/ylang check tests/json-escape-output-limit.yl >/dev/null
./build/ylang build tests/json-escape-output-limit.yl -o build/test-json-escape-output-limit >/dev/null
python3 - <<'PY'
from pathlib import Path
limit = 16 * 1024 * 1024
Path("build/json-escape-limit/value.txt").write_bytes(b"a" * (limit - 2))
PY
./build/test-json-escape-output-limit > build/json-escape-limit/exact.out
grep -Fxq 'true' build/json-escape-limit/exact.out
python3 - <<'PY'
from pathlib import Path
limit = 16 * 1024 * 1024
Path("build/json-escape-limit/value.txt").write_bytes(b"a" * (limit - 1))
PY
if ./build/test-json-escape-output-limit > build/json-escape-limit/overflow.out 2>&1; then
    echo "FAIL: json.escape accepted output larger than 16 MiB" >&2
    exit 1
fi
grep -q 'JSON output exceeds the 16 MiB limit' build/json-escape-limit/overflow.out
# Escaped control bytes expand; the escaped result must remain under the same cap.
python3 - <<'PY'
from pathlib import Path
limit = 16 * 1024 * 1024
Path("build/json-escape-limit/value.txt").write_bytes(b"\n" * (limit // 2))
PY
if ./build/test-json-escape-output-limit > build/json-escape-limit/control-overflow.out 2>&1; then
    echo "FAIL: json.escape accepted control-byte expansion above 16 MiB" >&2
    exit 1
fi
grep -q 'JSON output exceeds the 16 MiB limit' build/json-escape-limit/control-overflow.out

# std.terminal line input, typed parsing, flushing, and redirected stdin detection.
./build/ylang check tests/terminal-input.yl >/dev/null
./build/ylang build tests/terminal-input.yl -o build/test-terminal-input >/dev/null
printf 'Ada\n42\n1.5\nyes\n' | ./build/test-terminal-input > build/terminal-input.stdout
diff -u tests/expected-terminal-input.txt build/terminal-input.stdout

# std.ansi is usable by ordinary terminal programs without std.tui initialization.
./build/ylang check tests/ansi-module.yl >/dev/null
./build/ylang build tests/ansi-module.yl -o build/test-ansi-module >/dev/null
./build/test-ansi-module > build/ansi-module.out
printf '\033[31mred\033[0m\n\033[2J\033[H\n\033[?25l\n\033[?25h\n\033[?1049h\n\033[?1049l\n' > build/ansi-module.expected
cmp build/ansi-module.expected build/ansi-module.out

# Module loading must stop at the documented recursion-depth limit.
mkdir -p build/import-depth
i=0
while [ "$i" -lt 256 ]; do
    next=$((i + 1))
    if [ "$i" -lt 255 ]; then
        cat > "build/import-depth/module-$i.yl" <<EOF
from "./module-$next.yl" import chain_$next;
function chain_$i() -> int { return chain_$next(); }
EOF
    else
        cat > "build/import-depth/module-$i.yl" <<EOF
function chain_$i() -> int { return 1; }
EOF
    fi
    i=$next
done
cat > build/import-depth/main.yl <<'EOF'
from "./module-0.yl" import chain_0;
function main() -> int { return chain_0(); }
EOF
if ./build/ylang check build/import-depth/main.yl > build/import-depth/depth.out 2>&1; then
    echo "FAIL: an import chain beyond the module-depth limit was accepted" >&2
    exit 1
fi
grep -q 'E1027' build/import-depth/depth.out

# The module-count limit includes the root source file.
mkdir -p build/module-count
: > build/module-count/main.yl
i=0
while [ "$i" -lt 1024 ]; do
    printf 'function module_%s() -> int { return %s; }\n' "$i" "$i" > "build/module-count/module-$i.yl"
    printf 'from "./module-%s.yl" import module_%s;\n' "$i" "$i" >> build/module-count/main.yl
    i=$((i + 1))
done
if ./build/ylang check build/module-count/main.yl > build/module-count/count.out 2>&1; then
    echo "FAIL: a program importing more than 1,024 source modules was accepted" >&2
    exit 1
fi
grep -q 'E1028' build/module-count/count.out

# The aggregate root + imported source size is bounded before large reads.
mkdir -p build/module-size
printf 'from "./large.yl" import large_value;\nfunction main() -> int { return 0; }\n' > build/module-size/main.yl
python3 -c 'f = open("build/module-size/large.yl", "wb"); f.truncate(67108864); f.close()'
if ./build/ylang check build/module-size/main.yl > build/module-size/size.out 2>&1; then
    echo "FAIL: imported source exceeding the 64 MiB aggregate limit was accepted" >&2
    exit 1
fi
grep -q 'E1029' build/module-size/size.out

# The root file is rejected before allocating its contents.
python3 -c 'f = open("build/module-size/root-large.yl", "wb"); f.truncate(67108865); f.close()'
if ./build/ylang check build/module-size/root-large.yl > build/module-size/root-size.out 2>&1; then
    echo "FAIL: a root source exceeding 64 MiB was accepted" >&2
    exit 1
fi
grep -q 'E1029' build/module-size/root-size.out

# Imported source files with embedded NUL bytes must not be parsed as prefixes.
mkdir -p build/import-nul
printf 'from "./nul.yl" import imported;\nfunction main() -> int { return imported(); }\n' > build/import-nul/main.yl
python3 -c 'from pathlib import Path; Path("build/import-nul/nul.yl").write_bytes(b"\x00function imported() -> int { return 42; }\n")'
if ./build/ylang check build/import-nul/main.yl > build/import-nul/nul.out 2>&1; then
    echo "FAIL: an imported source with an embedded NUL byte was accepted" >&2
    exit 1
fi
grep -q 'error\[E1022\]' build/import-nul/nul.out

# Regression: semantic control-flow analysis must not revisit nested blocks
# exponentially (the Clang libFuzzer timeout exposed this).
python3 - <<'PY'
from pathlib import Path
import subprocess
p = Path("build/statement-depth/flow-linear.yl")
p.parent.mkdir(parents=True, exist_ok=True)
p.write_text("function main() -> int {\n" +
             "if (true) {\n" * 28 + "print(1);\n" +
             "}\n" * 28 + "return 0;\n}\n")
subprocess.run(["./build/ylang", "check", str(p)], check=True, timeout=5)
PY

# Deeply nested statements must fail with a bounded diagnostic, not exhaust the C stack.
mkdir -p build/statement-depth
{
    printf 'function main() -> int {\n'
    i=0
    while [ "$i" -lt 260 ]; do
        printf 'if (true) {\n'
        i=$((i + 1))
    done
    printf 'print(1);\n'
    i=0
    while [ "$i" -lt 260 ]; do
        printf '}\n'
        i=$((i + 1))
    done
    printf 'return 0;\n}\n'
} > build/statement-depth/deep.yl
if ./build/ylang check build/statement-depth/deep.yl > build/statement-depth/deep.out 2>&1; then
    echo "FAIL: deeply nested statements were accepted" >&2
    exit 1
fi
grep -q 'E1018' build/statement-depth/deep.out

# The nesting guard must also recover from deeply nested unbraced loop bodies.
{
    printf 'function main() -> int {\n'
    i=0
    while [ "$i" -lt 260 ]; do
        printf 'while (true) '
        i=$((i + 1))
    done
    printf 'print(1); return 0; }\n'
} > build/statement-depth/unbraced.yl
if ./build/ylang check build/statement-depth/unbraced.yl > build/statement-depth/unbraced.out 2>&1; then
    echo "FAIL: deeply nested unbraced statements were accepted" >&2
    exit 1
fi
grep -q 'E1018' build/statement-depth/unbraced.out

# Diagnostic output is capped while the compiler still returns a failure.
{
    printf 'function main() -> int {\n'
    i=0
    while [ "$i" -lt 110 ]; do
        printf 'print(missing_value);\n'
        i=$((i + 1))
    done
    printf 'return 0; }\n'
} > build/statement-depth/diagnostic-flood.yl
if ./build/ylang check build/statement-depth/diagnostic-flood.yl > build/statement-depth/diagnostic-flood.out 2>&1; then
    echo "FAIL: a program with 110 unresolved names was accepted" >&2
    exit 1
fi
diagnostic_count=$(grep -c 'error\[E2020\]' build/statement-depth/diagnostic-flood.out || true)
test "$diagnostic_count" -eq 100
grep -q 'too many diagnostics' build/statement-depth/diagnostic-flood.out

# Terminal control bytes in source excerpts and filenames must be escaped.
control_file="$(printf 'build/statement-depth/diagnostic-\001-name.yl')"
printf 'function main() -> int { print(missing_value); return 0; }\n' > "$control_file"
if ./build/ylang check "$control_file" > build/statement-depth/diagnostic-control.out 2>&1; then
    echo "FAIL: a source with an unresolved name was accepted" >&2
    exit 1
fi
grep -Fq '\x01' build/statement-depth/diagnostic-control.out
# Control bytes in the source excerpt itself must be escaped as printable text.
python3 - <<'PY'
from pathlib import Path
Path("build/statement-depth/source-control.yl").write_bytes(
    b"function main() -> int { \x01print(missing_value); return 0; }\n"
)
PY
if ./build/ylang check build/statement-depth/source-control.yl > build/statement-depth/source-control.out 2>&1; then
    echo "FAIL: source containing an invalid control byte was accepted" >&2
    exit 1
fi
grep -Fq '\x01' build/statement-depth/source-control.out


# Global help aliases must match their option forms.
./build/ylang help > build/cli-help.out
grep -q "Usage:" build/cli-help.out
./build/ylang --help > build/cli-help-option.out
diff -u build/cli-help.out build/cli-help-option.out
./build/ylang -h > build/cli-help-short.out
diff -u build/cli-help.out build/cli-help-short.out
./build/ylang version > build/cli-version.out
./build/ylang --version > build/cli-version-option.out
diff -u build/cli-version.out build/cli-version-option.out
./build/ylang -V > build/cli-version-short.out
diff -u build/cli-version.out build/cli-version-short.out
grep -Fq "$(cat VERSION)" build/cli-version.out


echo "All YLang tests passed."

# YLang 2.4 declaration and function syntax.
cat > build/syntax-2.4-basic.yl <<'EOF'
const LIMIT: int = 4 + 6;
let offset: int = 2;

fn int add(a: int, b: int) {
    return a + b;
}

fn void announce() {
    print("YLang 2.4");
}

fn int main() {
    let result: int = add(LIMIT, offset);
    mut counter: int = 0;
    counter = counter + 1;
    announce();
    print(result);
    print(counter);
    return 0;
}
EOF
./build/ylang check build/syntax-2.4-basic.yl >/dev/null
./build/ylang build build/syntax-2.4-basic.yl -o build/test-syntax-2.4-basic >/dev/null
./build/test-syntax-2.4-basic > build/syntax-2.4-basic.out
printf 'YLang 2.4\n12\n1\n' > build/syntax-2.4-basic.expected
diff -u build/syntax-2.4-basic.expected build/syntax-2.4-basic.out

# Immutable let bindings cannot be reassigned.
cat > build/syntax-2.4-let-reassign.yl <<'EOF'
fn int main() {
    let value: int = 1;
    value = 2;
    return value;
}
EOF
if ./build/ylang check build/syntax-2.4-let-reassign.yl > build/syntax-2.4-let-reassign.out 2>&1; then
    echo "FAIL: YLang 2.4 accepted reassignment of an immutable let binding" >&2
    exit 1
fi
grep -Fq "Cannot assign to an immutable binding." build/syntax-2.4-let-reassign.out

# const initializers must be compile-time expressions, unlike let and mut.
cat > build/syntax-2.4-const-runtime.yl <<'EOF'
fn int runtime_value() {
    return 7;
}
fn int main() {
    const value: int = runtime_value();
    return value;
}
EOF
if ./build/ylang check build/syntax-2.4-const-runtime.yl > build/syntax-2.4-const-runtime.out 2>&1; then
    echo "FAIL: YLang 2.4 accepted a runtime expression as a const initializer" >&2
    exit 1
fi
grep -Fq "A const initializer must be a compile-time constant expression." build/syntax-2.4-const-runtime.out

# The reserved move keyword is also a valid ownership-transfer expression.
cat > build/syntax-2.4-move.yl <<'EOF'
fn int main() {
    let first: owned_string = string.own("YLang");
    let transferred: owned_string = move(first);
    print(transferred);
    return 0;
}
EOF
./build/ylang check build/syntax-2.4-move.yl >/dev/null
./build/ylang build build/syntax-2.4-move.yl -o build/test-syntax-2.4-move >/dev/null
./build/test-syntax-2.4-move > build/syntax-2.4-move.out
printf 'YLang\n' > build/syntax-2.4-move.expected
diff -u build/syntax-2.4-move.expected build/syntax-2.4-move.out

# Fixed-width bitwise operations preserve the operand type and reject mixed widths.
cat > build/fixed-width-bitwise.yl <<'EOF'
fn int main() {
    let a: i8 = 6;
    let b: i8 = 3;
    let and_value: i8 = a & b;
    let or_value: i8 = a | b;
    let xor_value: i8 = a ^ b;
    let not_value: i8 = ~a;
    let left_value: i8 = a << i8(1);
    let right_value: i8 = i8(-8) >> i8(2);
    print(and_value, or_value, xor_value, not_value, left_value, right_value);
    return 0;
}
EOF
./build/ylang check build/fixed-width-bitwise.yl >/dev/null
./build/ylang build build/fixed-width-bitwise.yl -o build/fixed-width-bitwise >/dev/null
[ "$(./build/fixed-width-bitwise)" = "2 7 5 -7 12 -2" ]

cat > build/mixed-fixed-width-bitwise.yl <<'EOF'
fn int main() {
    let a: i8 = 1;
    let b: i16 = 2;
    let invalid: i8 = a & b;
    return invalid;
}
EOF
if ./build/ylang check build/mixed-fixed-width-bitwise.yl > build/mixed-fixed-width-bitwise.out 2>&1; then
    echo "FAIL: bitwise operator accepted mixed fixed-width types" >&2
    exit 1
fi
grep -Fq "Fixed-width bitwise operands require the same integer type" build/mixed-fixed-width-bitwise.out

cat > build/mixed-fixed-width-shift.yl <<'EOF'
fn int main() {
    let a: i8 = 1;
    let count: i16 = 2;
    let invalid: i8 = a << count;
    return invalid;
}
EOF
if ./build/ylang check build/mixed-fixed-width-shift.yl > build/mixed-fixed-width-shift.out 2>&1; then
    echo "FAIL: shift operator accepted mixed fixed-width types" >&2
    exit 1
fi
grep -Fq "Fixed-width shift operands require the same integer type" build/mixed-fixed-width-shift.out


# YLang 2.4 tuples: construction, nested access, mutation, function parameters,
# structural equality, and deterministic rejection of invalid tuple operations.
cat > build/tuple-core.yl <<'EOF'
fn int sum_pair(pair: (int, int)) {
    return pair.0 + pair.1;
}

fn int main() {
    let pair: (int, int) = (10, 20);
    let nested: ((int, int), bool) = ((1, 2), true);
    mut editable: (int, int) = (3, 4);
    editable.0 = 8;
    editable.1 = editable.1 + 1;

    let text_pair: (int, string) = (7, "ylang");
    let equal_pair: (int, string) = (7, "ylang");

    print(pair.0, pair.1);
    print(nested.0.0, nested.0.1, nested.1);
    print(editable.0, editable.1);
    print(sum_pair(pair));
    print(text_pair == equal_pair);
    return 0;
}
EOF
./build/ylang check build/tuple-core.yl >/dev/null
./build/ylang build build/tuple-core.yl -o build/tuple-core >/dev/null
cat > build/tuple-core.expected <<'EOF'
10 20
1 2 true
8 5
30
true
EOF
./build/tuple-core > build/tuple-core.out
diff -u build/tuple-core.expected build/tuple-core.out

cat > build/tuple-invalid-index.yl <<'EOF'
fn int main() {
    let pair: (int, int) = (1, 2);
    return pair.2;
}
EOF
if ./build/ylang check build/tuple-invalid-index.yl > build/tuple-invalid-index.out 2>&1; then
    echo "FAIL: tuple access accepted an out-of-range element index" >&2
    exit 1
fi
grep -Fq "Tuple element index is out of range" build/tuple-invalid-index.out

cat > build/tuple-type-mismatch.yl <<'EOF'
fn int main() {
    let pair: (int, bool) = (1, 2);
    return 0;
}
EOF
if ./build/ylang check build/tuple-type-mismatch.yl > build/tuple-type-mismatch.out 2>&1; then
    echo "FAIL: tuple annotation accepted an element with the wrong type" >&2
    exit 1
fi
grep -Fq "Variable initializer type mismatch" build/tuple-type-mismatch.out


# YLang 2.4 tuple return values and evaluation-order guarantees.
# Calls nested inside tuple literals must execute from left to right, even
# when the tuple is nested and returned by value from a function.
cat > build/tuple-return-order.yl <<'EOF'
fn int tuple_first() {
    print(1);
    return 10;
}

fn int tuple_second() {
    print(2);
    return 20;
}

fn int tuple_third() {
    print(3);
    return 30;
}

fn (int, int) tuple_pair_from_calls() {
    return (tuple_first(), tuple_second());
}

fn ((int, int), int) tuple_nested_from_calls() {
    return ((tuple_first(), tuple_second()), tuple_third());
}

fn int main() {
    let pair: (int, int) = tuple_pair_from_calls();
    print(pair.0, pair.1);

    let nested: ((int, int), int) = tuple_nested_from_calls();
    print(nested.0.0, nested.0.1, nested.1);
    print(nested == ((10, 20), 30));
    return 0;
}
EOF
./build/ylang check build/tuple-return-order.yl >/dev/null
./build/ylang build build/tuple-return-order.yl -o build/tuple-return-order >/dev/null
cat > build/tuple-return-order.expected <<'EOF'
1
2
10 20
1
2
3
10 20 30
true
EOF
./build/tuple-return-order > build/tuple-return-order.out
diff -u build/tuple-return-order.expected build/tuple-return-order.out

# An immutable tuple binding does not become mutable through element access.
cat > build/tuple-immutable-element-write.yl <<'EOF'
fn int main() {
    let pair: (int, int) = (1, 2);
    pair.0 = 3;
    return pair.0;
}
EOF
if ./build/ylang check build/tuple-immutable-element-write.yl > build/tuple-immutable-element-write.out 2>&1; then
    echo "FAIL: tuple element assignment bypassed immutable binding checks" >&2
    exit 1
fi
grep -Fq "Cannot assign to an immutable binding." build/tuple-immutable-element-write.out

# Tuple type declarations are capped at the same 64-element limit as tuple values.
{
    printf 'fn int main() {\n    let too_many: ('
    i=0
    while [ "$i" -lt 65 ]; do
        [ "$i" -eq 0 ] || printf ', '
        printf 'int'
        i=$((i + 1))
    done
    printf ') = 0;\n    return 0;\n}\n'
} > build/tuple-too-many-type-elements.yl
if ./build/ylang check build/tuple-too-many-type-elements.yl > build/tuple-too-many-type-elements.out 2>&1; then
    echo "FAIL: a tuple type with more than 64 elements was accepted" >&2
    exit 1
fi
grep -Fq "A tuple type cannot contain more than 64 element types." build/tuple-too-many-type-elements.out


# Fixed-size arrays can store tuple values and pass them to array parameters.
# Each tuple stays a value type: indexing an array yields the complete tuple.
cat > build/tuple-array.yl <<'EOF'
fn int sum_pairs(pairs: (int, int)[]) {
    return pairs[0].0 + pairs[0].1 + pairs[1].0 + pairs[1].1;
}

fn int main() {
    let pairs: (int, int)[2] = [(1, 2), (3, 4)];
    let first: (int, int) = pairs[0];
    let second: (int, int) = pairs[1];

    print(first.0, first.1);
    print(second.0, second.1);
    print(sum_pairs(pairs));
    return 0;
}
EOF
./build/ylang check build/tuple-array.yl >/dev/null
./build/ylang build build/tuple-array.yl -o build/tuple-array >/dev/null
cat > build/tuple-array.expected <<'EOF'
1 2
3 4
10
EOF
./build/tuple-array > build/tuple-array.out
diff -u build/tuple-array.expected build/tuple-array.out


# Type nesting is bounded and produces a source diagnostic instead of exhausting
# the parser's C stack on deeply nested tuple types.
{
    type='(int, int)'
    i=0
    while [ "$i" -lt 66 ]; do
        type="($type, int)"
        i=$((i + 1))
    done
    printf 'fn int main() {\n    let value: %s = 0;\n    return 0;\n}\n' "$type" \
        > build/type-depth.yl
}
if ./build/ylang check build/type-depth.yl > build/type-depth.out 2>&1; then
    echo "FAIL: an excessively nested tuple type was accepted" >&2
    exit 1
fi
grep -Fq "Type nesting exceeds the maximum supported depth of 64." build/type-depth.out


# YLang 2.4: first owned dynamic collection vertical slice (Array<int>).
cat > build/dynamic-array-core.yl <<'EOF'
fn Array<int> make_values() {
    mut values: Array<int> = array.new(2);
    array.push(values, 10);
    array.push(values, 20);
    return move(values);
}

fn int sum_values(values: Array<int>) {
    return array.get(values, 0) + array.get(values, 1);
}

fn int main() {
    mut values: Array<int> = make_values();
    print(array.length(values));
    print(array.get(values, 0));
    print(array.get(values, 1));
    print(array.set(values, 1, 25));
    print(array.get(values, 1));
    print(array.resize(values, 4));
    print(array.length(values));
    print(array.get(values, 2));
    print(sum_values(move(values)));
    return 0;
}
EOF
./build/ylang check build/dynamic-array-core.yl >/dev/null
./build/ylang build build/dynamic-array-core.yl -o build/dynamic-array-core >/dev/null
cat > build/dynamic-array-core.expected <<'EOF'
2
10
20
true
25
true
4
0
35
EOF
./build/dynamic-array-core > build/dynamic-array-core.out
diff -u build/dynamic-array-core.expected build/dynamic-array-core.out

# Scope cleanup must release dynamic arrays before process shutdown.
YLANG_MEMORY_STATS=1 ./build/dynamic-array-core > build/dynamic-array-core.memory.stdout 2> build/dynamic-array-core.memory.stderr
diff -u build/dynamic-array-core.expected build/dynamic-array-core.memory.stdout
grep -Fq "YLang dynamic array stats: live_arrays=0" build/dynamic-array-core.memory.stderr

cat > build/dynamic-array-scope-cleanup.yl <<'EOF'
fn int early_return() {
    mut values: Array<int> = array.new(3);
    array.push(values, 41);
    return 7;
}

fn int main() {
    {
        mut scoped: Array<int> = array.new(4);
        array.push(scoped, 10);
    }
    print(early_return());
    return 0;
}
EOF
./build/ylang check build/dynamic-array-scope-cleanup.yl >/dev/null
./build/ylang build build/dynamic-array-scope-cleanup.yl -o build/dynamic-array-scope-cleanup >/dev/null
[ "$(YLANG_MEMORY_STATS=1 ./build/dynamic-array-scope-cleanup 2> build/dynamic-array-scope-cleanup.stderr)" = "7" ]
grep -Fq "YLang dynamic array stats: live_arrays=0" build/dynamic-array-scope-cleanup.stderr

# break and continue must clean every owned array in nested active scopes.
cat > build/dynamic-array-loop-cleanup.yl <<'EOF'
fn int main() {
    mut index: int = 0;
    while (index < 4) {
        {
            mut values: Array<int> = array.new(2);
            array.push(values, index);
            index = index + 1;
            if (index == 1) {
                continue;
            }
            if (index == 3) {
                break;
            }
        }
    }
    print(index);
    return 0;
}
EOF
./build/ylang check build/dynamic-array-loop-cleanup.yl >/dev/null
./build/ylang build build/dynamic-array-loop-cleanup.yl -o build/dynamic-array-loop-cleanup >/dev/null
[ "$(YLANG_MEMORY_STATS=1 ./build/dynamic-array-loop-cleanup 2> build/dynamic-array-loop-cleanup.stderr)" = "3" ]
grep -Fq "YLang dynamic array stats: live_arrays=0" build/dynamic-array-loop-cleanup.stderr

# Explicit release consumes the owner.
cat > build/dynamic-array-free.yl <<'EOF'
fn int main() {
    let values: Array<int> = array.new(1);
    print(array.free(values));
    return 0;
}
EOF
./build/ylang check build/dynamic-array-free.yl >/dev/null
./build/ylang build build/dynamic-array-free.yl -o build/dynamic-array-free >/dev/null
[ "$(./build/dynamic-array-free)" = "true" ]

cat > build/dynamic-array-use-after-free.yl <<'EOF'
fn int main() {
    let values: Array<int> = array.new(1);
    array.free(values);
    print(array.length(values));
    return 0;
}
EOF
if ./build/ylang check build/dynamic-array-use-after-free.yl > build/dynamic-array-use-after-free.out 2>&1; then
    echo "FAIL: a freed dynamic array owner remained usable" >&2
    exit 1
fi
grep -Fq "This value was already moved and cannot be used again." build/dynamic-array-use-after-free.out

# A dynamic array handle cannot be copied into another owner.
cat > build/dynamic-array-copy.yl <<'EOF'
fn int main() {
    let first: Array<int> = array.new(1);
    let second: Array<int> = first;
    return 0;
}
EOF
if ./build/ylang check build/dynamic-array-copy.yl > build/dynamic-array-copy.out 2>&1; then
    echo "FAIL: dynamic array ownership was copied implicitly" >&2
    exit 1
fi
grep -Fq "Initializing Array<int> from another variable copies ownership." build/dynamic-array-copy.out

# A function taking Array<int> owns the argument; callers must transfer it.
cat > build/dynamic-array-copy-argument.yl <<'EOF'
fn int consume(values: Array<int>) {
    return array.length(values);
}
fn int main() {
    let values: Array<int> = array.new(1);
    return consume(values);
}
EOF
if ./build/ylang check build/dynamic-array-copy-argument.yl > build/dynamic-array-copy-argument.out 2>&1; then
    echo "FAIL: passing a dynamic array copied its owner" >&2
    exit 1
fi
grep -Fq "Passing an Array<int> variable copies ownership." build/dynamic-array-copy-argument.out

# Dynamic arrays currently support int elements only.
cat > build/dynamic-array-unsupported-element.yl <<'EOF'
fn int main() {
    let values: Array<float> = array.new(2);
    return 0;
}
EOF
if ./build/ylang check build/dynamic-array-unsupported-element.yl > build/dynamic-array-unsupported-element.out 2>&1; then
    echo "FAIL: Array<float> was accepted before its storage rules were implemented" >&2
    exit 1
fi
grep -Fq "Array<T> currently supports int elements only." build/dynamic-array-unsupported-element.out

# Runtime bounds failures are deterministic.
cat > build/dynamic-array-bounds.yl <<'EOF'
fn int main() {
    let values: Array<int> = array.new(1);
    array.get(values, 0);
    return 0;
}
EOF
./build/ylang build build/dynamic-array-bounds.yl -o build/dynamic-array-bounds >/dev/null
if ./build/dynamic-array-bounds > build/dynamic-array-bounds.out 2>&1; then
    echo "FAIL: out-of-bounds dynamic array access succeeded" >&2
    exit 1
else
    status=$?
    test "$status" -eq 70
fi
grep -Fq "array.get index is out of bounds" build/dynamic-array-bounds.out

# Invalid allocation capacities fail at runtime instead of wrapping.
cat > build/dynamic-array-invalid-capacity.yl <<'EOF'
fn int main() {
    let values: Array<int> = array.new(-1);
    return 0;
}
EOF
./build/ylang build build/dynamic-array-invalid-capacity.yl -o build/dynamic-array-invalid-capacity >/dev/null
if ./build/dynamic-array-invalid-capacity > build/dynamic-array-invalid-capacity.out 2>&1; then
    echo "FAIL: negative Array<int> capacity was accepted" >&2
    exit 1
else
    status=$?
    test "$status" -eq 70
fi
grep -Fq "array.new capacity is outside the supported range" build/dynamic-array-invalid-capacity.out

# Resize capacity overflow is reported without changing the live array.
cat > build/dynamic-array-resize-limit.yl <<'EOF'
fn int main() {
    mut values: Array<int> = array.new(2);
    array.push(values, 73);
    if (array.resize(values, 16777217)) {
        return 1;
    }
    if (array.length(values) != 1) {
        return 2;
    }
    if (array.get(values, 0) != 73) {
        return 3;
    }
    print("resize-limit-ok");
    return 0;
}
EOF
./build/ylang check build/dynamic-array-resize-limit.yl >/dev/null
./build/ylang build build/dynamic-array-resize-limit.yl -o build/dynamic-array-resize-limit >/dev/null
[ "$(YLANG_MEMORY_STATS=1 ./build/dynamic-array-resize-limit 2> build/dynamic-array-resize-limit.stderr)" = "resize-limit-ok" ]
grep -Fq "YLang dynamic array stats: live_arrays=0" build/dynamic-array-resize-limit.stderr

# Array<int> cannot be stored globally or in a struct until aggregate drop glue exists.
cat > build/dynamic-array-global.yl <<'EOF'
let values: Array<int> = array.new(2);
fn int main() { return 0; }
EOF
if ./build/ylang check build/dynamic-array-global.yl > build/dynamic-array-global.out 2>&1; then
    echo "FAIL: global Array<int> owner was accepted" >&2
    exit 1
fi
grep -Fq "Global Array<int> owners are not supported." build/dynamic-array-global.out

# Content mutation of an immutable array binding is rejected.
cat > build/dynamic-array-immutable-mutation.yl <<'EOF'
fn int main() {
    let values: Array<int> = array.new(1);
    array.push(values, 10);
    return 0;
}
EOF
if ./build/ylang check build/dynamic-array-immutable-mutation.yl > build/dynamic-array-immutable-mutation.out 2>&1; then
    echo "FAIL: mutation through an immutable Array<int> binding was accepted" >&2
    exit 1
fi
grep -Fq "Mutating an Array<int> requires a mutable binding." build/dynamic-array-immutable-mutation.out

# Function return types are still checked when the declared type is Array<int>.
cat > build/dynamic-array-return-type.yl <<'EOF'
fn Array<int> invalid_array() {
    return 42;
}
fn int main() {
    return 0;
}
EOF
if ./build/ylang check build/dynamic-array-return-type.yl > build/dynamic-array-return-type.out 2>&1; then
    echo "FAIL: a function returning Array<int> accepted an int return value" >&2
    exit 1
fi
grep -Fq "Expected a Array<int> return value" build/dynamic-array-return-type.out


# Tuple mutation evaluates each right-hand side exactly once, including nested paths.
cat > build/tuple-assignment-order.yl <<'EOF'
fn int next_value() {
    print("rhs");
    return 41;
}

fn int main() {
    mut pair: (int, int) = (1, 2);
    mut nested: ((int, int), bool) = ((3, 4), true);
    pair.0 = next_value();
    nested.0.1 = next_value();
    print(pair.0, pair.1);
    print(nested.0.0, nested.0.1, nested.1);
    return 0;
}
EOF
./build/ylang check build/tuple-assignment-order.yl >/dev/null
./build/ylang build build/tuple-assignment-order.yl -o build/tuple-assignment-order >/dev/null
cat > build/tuple-assignment-order.expected <<'EOF'
rhs
rhs
41 2
3 41 true
EOF
./build/tuple-assignment-order > build/tuple-assignment-order.out
diff -u build/tuple-assignment-order.expected build/tuple-assignment-order.out

# Tuple element assignment must preserve the element's declared type.
cat > build/tuple-assignment-type.yl <<'EOF'
fn int main() {
    mut pair: (int, bool) = (1, true);
    pair.0 = true;
    return 0;
}
EOF
if ./build/ylang check build/tuple-assignment-type.yl > build/tuple-assignment-type.out 2>&1; then
    echo "FAIL: tuple element assignment accepted a mismatched value type" >&2
    exit 1
fi
grep -Fq "Assignment type mismatch" build/tuple-assignment-type.out

# Nested tuple access must reject an index that is valid on the outer tuple
# but invalid on the selected inner tuple.
cat > build/tuple-nested-invalid-index.yl <<'EOF'
fn int main() {
    let nested: ((int, bool), int) = ((1, true), 2);
    return nested.0.2;
}
EOF
if ./build/ylang check build/tuple-nested-invalid-index.yl > build/tuple-nested-invalid-index.out 2>&1; then
    echo "FAIL: nested tuple access accepted an out-of-range inner index" >&2
    exit 1
fi
grep -Fq "Tuple element index is out of range" build/tuple-nested-invalid-index.out


# Owned aggregate values are rejected in tuples until aggregate move/drop glue exists.
cat > build/tuple-owned-array-reject.yl <<'EOF'
fn int main() {
    mut values: Array<int> = array.new(1);
    let invalid: (Array<int>, int) = (values, 1);
    return 0;
}
EOF
if ./build/ylang check build/tuple-owned-array-reject.yl > build/tuple-owned-array-reject.out 2>&1; then
    echo "FAIL: tuple accepted an owned Array<int> element without aggregate drop glue" >&2
    exit 1
fi
grep -Fq "This owning or borrowed value cannot currently be stored in a tuple." build/tuple-owned-array-reject.out


# Random standard module: inclusive integer bounds, [0, 1) floats, booleans,
# and deterministic output after reseeding.
cat > build/random-basic.yl <<'EOF'
import std.random;

fn int main() {
    random.seed(12345);
    let first: int = random.integer(10, 20);
    let fraction: float = random.decimal();
    let flag: bool = random.boolean();
    if (first < 10 || first > 20) { return 1; }
    if (fraction < 0.0 || fraction >= 1.0) { return 2; }
    if (flag) { print("bool-ok"); } else { print("bool-ok"); }
    random.seed(12345);
    if (random.integer(10, 20) != first) { return 3; }
    print("random-ok");
    return 0;
}
EOF
./build/ylang check build/random-basic.yl >/dev/null
./build/ylang build build/random-basic.yl -o build/random-basic >/dev/null
printf 'bool-ok\nrandom-ok\n' > build/random-basic.expected
./build/random-basic > build/random-basic.out
diff -u build/random-basic.expected build/random-basic.out

cat > build/random-wrong-arity.yl <<'EOF'
fn int main() {
    random.integer(1);
    return 0;
}
EOF
if ./build/ylang check build/random-wrong-arity.yl > build/random-wrong-arity.out 2>&1; then
    echo "FAIL: random.int accepted the wrong arity" >&2
    exit 1
fi
grep -Fq 'E2100' build/random-wrong-arity.out

cat > build/random-wrong-type.yl <<'EOF'
fn int main() {
    random.integer(1.0, 2);
    return 0;
}
EOF
if ./build/ylang check build/random-wrong-type.yl > build/random-wrong-type.out 2>&1; then
    echo "FAIL: random.int accepted a non-integer argument" >&2
    exit 1
fi
grep -Fq 'E2101' build/random-wrong-type.out

cat > build/random-invalid-range.yl <<'EOF'
fn int main() {
    random.integer(20, 10);
    return 0;
}
EOF
./build/ylang build build/random-invalid-range.yl -o build/random-invalid-range >/dev/null
if ./build/random-invalid-range > build/random-invalid-range.out 2>&1; then
    echo "FAIL: random.int accepted a minimum greater than its maximum" >&2
    exit 1
else
    status=$?
    test "$status" -eq 70
fi
grep -Fq 'random.integer minimum exceeds maximum' build/random-invalid-range.out

# Unicode string and f-string escapes decode fixed-width code points to UTF-8.
cat > build/unicode-escapes.yl <<'EOF'
fn int main() {
    let text: string = "\u0041 \U0001F600";
    let message: string = f"Escaped: \u0041";
    print(text);
    print(message);
    return 0;
}
EOF
./build/ylang build build/unicode-escapes.yl -o build/unicode-escapes >/dev/null
./build/unicode-escapes > build/unicode-escapes.out
cat > build/unicode-escapes.expected <<'EOF'
A 😀
Escaped: A
EOF
diff -u build/unicode-escapes.expected build/unicode-escapes.out

# Unicode chr values are scalar values; conversion and UTF-8 output are checked.
cat > build/unicode-chr.yl <<'EOF'
fn int get_codepoint(value: chr) {
    return std::ord(value);
}

fn int main() {
    let smile: chr = std::chr(128512);
    let euro: chr = std::chr(8364);
    let letter: chr = std::chr(65);
    let max_scalar: chr = std::chr(1114111);
    print(smile);
    print(euro);
    print(letter);
    print(get_codepoint(smile));
    print(std::ord(euro));
    print(std::ord(max_scalar));
    print(max_scalar);
    print(to_string(smile));
    return 0;
}
EOF
./build/ylang build build/unicode-chr.yl -o build/unicode-chr >/dev/null
./build/unicode-chr > build/unicode-chr.out
cat > build/unicode-chr.expected <<'EOF'
😀
€
A
128512
8364
1114111
􏿿
😀
EOF
diff -u build/unicode-chr.expected build/unicode-chr.out

cat > build/unicode-chr-invalid.yl <<'EOF'
fn int main() {
    let invalid: chr = std::chr(1114112);
    print(invalid);
    return 0;
}
EOF
./build/ylang build build/unicode-chr-invalid.yl -o build/unicode-chr-invalid >/dev/null
if ./build/unicode-chr-invalid > build/unicode-chr-invalid.out 2>&1; then
    echo "FAIL: std::chr accepted a code point above U+10FFFF" >&2
    exit 1
else
    status=$?
    test "$status" -eq 70
fi
grep -Fq 'std::chr expects a valid Unicode scalar value' build/unicode-chr-invalid.out

cat > build/unicode-chr-surrogate.yl <<'EOF'
fn int main() {
    let invalid: chr = std::chr(55296);
    return 0;
}
EOF
./build/ylang build build/unicode-chr-surrogate.yl -o build/unicode-chr-surrogate >/dev/null
if ./build/unicode-chr-surrogate > build/unicode-chr-surrogate.out 2>&1; then
    echo "FAIL: std::chr accepted a surrogate code point" >&2
    exit 1
else
    status=$?
    test "$status" -eq 70
fi
grep -Fq 'std::chr expects a valid Unicode scalar value' build/unicode-chr-surrogate.out

cat > build/unicode-chr-negative.yl <<'EOF'
fn int main() {
    let invalid: chr = std::chr(-1);
    return 0;
}
EOF
./build/ylang build build/unicode-chr-negative.yl -o build/unicode-chr-negative >/dev/null
if ./build/unicode-chr-negative > build/unicode-chr-negative.out 2>&1; then
    echo "FAIL: std::chr accepted a negative code point" >&2
    exit 1
else
    status=$?
    test "$status" -eq 70
fi
grep -Fq 'std::chr expects a valid Unicode scalar value' build/unicode-chr-negative.out

cat > build/unicode-ord-wrong-type.yl <<'EOF'
fn int main() {
    return std::ord(65);
}
EOF
if ./build/ylang check build/unicode-ord-wrong-type.yl > build/unicode-ord-wrong-type.out 2>&1; then
    echo "FAIL: std::ord accepted a non-chr argument" >&2
    exit 1
fi
grep -Fq 'std::ord expects a chr Unicode character' build/unicode-ord-wrong-type.out

cat > build/unicode-chr-nul.yl <<'EOF'
fn int main() {
    let nul: chr = std::chr(0);
    print(nul);
    return 0;
}
EOF
./build/ylang build build/unicode-chr-nul.yl -o build/unicode-chr-nul >/dev/null
./build/unicode-chr-nul > build/unicode-chr-nul.out
printf '\000\n' > build/unicode-chr-nul.expected
cmp build/unicode-chr-nul.expected build/unicode-chr-nul.out

# Mutable reference parameters are writable, including compound assignments.
cat > build/write-through-reference-parameter.yl <<'EOF'
fn int update(value: &mut int) {
    *value = 40;
    *value += 2;
    return 0;
}
fn int main() {
    let mut value: int = 10;
    update(&mut value);
    print(value);
    return 0;
}
EOF
./build/ylang build build/write-through-reference-parameter.yl -o build/write-through-reference-parameter >/dev/null
[ "$(./build/write-through-reference-parameter)" = "42" ]


# A mutable reference can replace a non-owning aggregate value as a whole.
cat > build/write-through-struct-reference.yl <<'EOF'
struct ReferenceWritePoint {
    int x;
    int y;
}
fn int main() {
    let mut point: ReferenceWritePoint = ReferenceWritePoint(1, 2);
    {
        let reference: &mut ReferenceWritePoint = &mut point;
        *reference = ReferenceWritePoint(8, 9);
    }
    print(point.x, point.y);
    return 0;
}
EOF
./build/ylang build build/write-through-struct-reference.yl -o build/write-through-struct-reference >/dev/null
[ "$(./build/write-through-struct-reference)" = "8 9" ]


# Replacing an owned binding releases the previous allocation and transfers
# the replacement without copying or leaking either owner.
cat > build/owned-string-replacement.yl <<'EOF'
function main() -> int {
    let mut owned_string current = string.own("old");
    let owned_string replacement = string.own("new");
    current = move(replacement);
    print(current);
    return 0;
}
EOF
./build/ylang build build/owned-string-replacement.yl -o build/owned-string-replacement >/dev/null
YLANG_MEMORY_STATS=1 ./build/owned-string-replacement > build/owned-string-replacement.out 2> build/owned-string-replacement.err
printf 'new\n' > build/owned-string-replacement.expected
diff -u build/owned-string-replacement.expected build/owned-string-replacement.out
grep -Eq 'YLang memory stats: tracked_allocations=0 tracked_bytes=0' build/owned-string-replacement.err

# Ownership can pass through a callee and return to the caller exactly once.
cat > build/owned-string-forward-return.yl <<'EOF'
function relay(owned_string value) -> owned_string {
    return move(value);
}
function main() -> int {
    let owned_string original = string.own("transferred");
    let owned_string result = relay(move(original));
    print(result);
    return 0;
}
EOF
./build/ylang build build/owned-string-forward-return.yl -o build/owned-string-forward-return >/dev/null
YLANG_MEMORY_STATS=1 ./build/owned-string-forward-return > build/owned-string-forward-return.out 2> build/owned-string-forward-return.err
printf 'transferred\n' > build/owned-string-forward-return.expected
diff -u build/owned-string-forward-return.expected build/owned-string-forward-return.out
grep -Eq 'YLang memory stats: tracked_allocations=0 tracked_bytes=0' build/owned-string-forward-return.err


# A mutable reference can replace an Array<int> owner by moving another array.
# The old allocation is released before the new handle is installed.
cat > build/replace-array-through-reference.yl <<'EOF'
fn int main() {
    mut values: Array<int> = array.new(2);
    array.push(values, 10);
    mut replacement: Array<int> = array.new(1);
    array.push(replacement, 42);
    {
        let reference: &mut Array<int> = &mut values;
        *reference = move(replacement);
    }
    print(array.length(values), array.get(values, 0));
    return 0;
}
EOF
./build/ylang build build/replace-array-through-reference.yl -o build/replace-array-through-reference >/dev/null
YLANG_MEMORY_STATS=1 ./build/replace-array-through-reference > build/replace-array-through-reference.out 2> build/replace-array-through-reference.err
printf '1 42\n' > build/replace-array-through-reference.expected
diff -u build/replace-array-through-reference.expected build/replace-array-through-reference.out
grep -Fq "YLang dynamic array stats: live_arrays=0" build/replace-array-through-reference.err


# A reference assignment must not silently copy another dynamic-array owner.
cat > build/copy-array-through-reference.yl <<'EOF'
fn int main() {
    mut values: Array<int> = array.new(1);
    mut replacement: Array<int> = array.new(1);
    let reference: &mut Array<int> = &mut values;
    *reference = replacement;
    return 0;
}
EOF
if ./build/ylang check build/copy-array-through-reference.yl > build/copy-array-through-reference.out 2>&1; then
    echo "FAIL: dynamic-array ownership was copied through a reference" >&2
    exit 1
fi
grep -Fq "Assigning an Array<int> variable copies ownership." build/copy-array-through-reference.out



# YLang 2.4.0.1 filesystem API regression coverage.
cat > build/fs-api-test.yl <<'EOF'
from std.fs import create_dir, exists, is_dir, is_file, list_dir, move_path, remove, rename, write_text;
fn int main() {
    let root: string = "build/fs-api-fixture";
    let nested: string = "build/fs-api-fixture/nested";
    let source: string = "build/fs-api-fixture/source.txt";
    let collision_source: string = "build/fs-api-fixture/collision-source.txt";
    let occupied: string = "build/fs-api-fixture/occupied.txt";
    let moved: string = "build/fs-api-fixture/nested/moved.txt";

    // Make reruns safe after an interrupted test process.
    remove(moved);
    remove(source);
    remove(collision_source);
    remove(occupied);
    remove(nested);
    remove(root);

    if (!create_dir(root)) { return 1; }
    if (create_dir(root)) { return 2; }
    if (create_dir("build/fs-api-fixture/missing/child")) { return 20; }
    let empty_listing: owned_string = list_dir("build/fs-api-fixture/missing");
    if (string.length(empty_listing) != 0) { return 21; }
    if (remove("build/fs-api-fixture/missing")) { return 22; }
    if (!create_dir(nested)) { return 3; }
    if (!write_text(source, "filesystem")) { return 4; }
    if (!write_text(collision_source, "keep-source")) { return 5; }
    if (!write_text(occupied, "keep-destination")) { return 6; }

    if (!is_file(source) || !is_dir(root) || is_dir(source) || is_file(root)) { return 7; }
    if (remove(root)) { return 8; }
    if (move_path(collision_source, occupied)) { return 9; }
    if (!exists(collision_source) || !exists(occupied)) { return 10; }
    if (!remove(collision_source) || !remove(occupied)) { return 11; }

    let entries: owned_string = list_dir(root);
    if (!string.contains(entries, "source.txt") || !string.contains(entries, "nested")) { return 12; }
    if (string.contains(entries, ".\n")) { return 13; }

    if (!move_path(source, moved)) { return 14; }
    if (exists(source) || !exists(moved)) { return 15; }
    if (move_path(moved, moved)) { return 16; }
    if (!rename(moved, source)) { return 17; }
    if (!remove(source) || exists(source)) { return 18; }
    if (!remove(nested) || !remove(root)) { return 19; }
    return 0;
}
EOF
YLANG_PATH=stdlib ./build/ylang build build/fs-api-test.yl -o build/fs-api-test >/dev/null
./build/fs-api-test

# std.process child executable verifies direct launch and exit-status propagation.
cat > build/process-child.c <<'EOF'
#include <stdio.h>
int main(void) { fputs("child-output\n", stdout); return 23; }
EOF
"${CC:-gcc}" -std=c17 -Wall -Wextra -Wpedantic build/process-child.c -o build/process-child
cat > build/process-large-output.c <<'EOF'
#include <stdio.h>
#include <string.h>
int main(void) {
    char block[65536];
    memset(block, 'x', sizeof(block));
    for (int i = 0; i < 1025; i++) {
        if (fwrite(block, 1U, sizeof(block), stdout) != sizeof(block) ||
            fflush(stdout) != 0) return 2;
    }
    FILE *marker = fopen("build/process-large-output.completed", "wb");
    if (!marker) return 3;
    if (fputs("completed\n", marker) < 0) {
        fclose(marker);
        return 4;
    }
    return fclose(marker) == 0 ? 0 : 5;
}
EOF
"${CC:-gcc}" -std=c17 -Wall -Wextra -Wpedantic build/process-large-output.c -o build/process-large-output
process_child_path=build/process-child
process_large_output_path=build/process-large-output
if [ -f build/process-child.exe ]; then process_child_path=build/process-child.exe; fi
if [ -f build/process-large-output.exe ]; then process_large_output_path=build/process-large-output.exe; fi
# std.process: direct execution and explicitly requested shell execution.
cat > build/process-api-test.yl <<EOF
import std.process;
fn int main() {
    let int shell_status = process.shell("exit 7");
    if (shell_status != 7) { return 1; }
    let int missing_status = process.run("ylang-process-command-that-does-not-exist");
    if (missing_status != -1) { return 2; }
    let int child_status = process.run("$process_child_path");
    if (child_status != 23) { return 3; }
    let owned_string captured = process.output("$process_child_path");
    if (!string.contains(captured, "child-output")) { return 4; }
    let owned_string missing_output = process.output("ylang-process-command-that-does-not-exist");
    if (string.length(missing_output) != 0) { return 5; }
    let owned_string oversized_output = process.output("${process_large_output_path}");
    if (string.length(oversized_output) != 0) { return 6; }
    return 0;
}
EOF
YLANG_PATH=stdlib ./build/ylang check build/process-api-test.yl >/dev/null
YLANG_PATH=stdlib ./build/ylang build build/process-api-test.yl -o build/process-api-test >/dev/null
rm -f build/process-large-output.completed
./build/process-api-test
if [ ! -s build/process-large-output.completed ]; then
    echo "FAIL: process.output did not drain the complete oversized child output" >&2
    exit 1
fi
rm -f build/process-large-output.completed
