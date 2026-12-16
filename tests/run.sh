#!/bin/sh
set -eux

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"
python3 tests/check_english_diagnostics.py
python3 -m unittest discover -s tests -p 'test_sdl2_mixer_config.py' -v

EXPECTED_VERSION=$(cat VERSION)
./build/ylang --version | grep -Fq "$EXPECTED_VERSION"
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
    grep -Fq "Build succeeded: build/debug-launch-test" build/debug-launch.out
fi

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
grep -q 'E1002' build/missing-semicolon.out
grep -q "missing ';' before this token" build/missing-semicolon.out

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

# Selective import aliases expose only the local alias while binding the original declaration.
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
function main() -> int {
    return reusable_one();
}
EOF
if ./build/ylang check build/imports/alias-original-hidden.yl > build/alias-original-hidden.out 2>&1; then
    echo "FAIL: the original imported name remained visible after aliasing" >&2
    exit 1
fi
grep -q 'Call to an unknown function' build/alias-original-hidden.out

cat > build/imports/duplicate-alias.yl <<'EOF'
from "./reusable.yl" import reusable_one as selected;
from "./reusable.yl" import reusable_two as selected;
function main() -> int { return 0; }
EOF
if ./build/ylang check build/imports/duplicate-alias.yl > build/duplicate-alias.out 2>&1; then
    echo "FAIL: duplicate import aliases were accepted" >&2
    exit 1
fi
grep -q 'E1025' build/duplicate-alias.out

cat > build/imports/alias-local-collision.yl <<'EOF'
from "./reusable.yl" import reusable_one as selected;
function selected() -> int { return 99; }
function main() -> int { return 0; }
EOF
if ./build/ylang check build/imports/alias-local-collision.yl > build/alias-local-collision.out 2>&1; then
    echo "FAIL: an import alias colliding with a local declaration was accepted" >&2
    exit 1
fi
grep -q 'E1025' build/alias-local-collision.out

# Standard-library source modules resolve without YLANG_PATH.
cat > build/imports/std-selective.yl <<'EOF'
from std.math import sqrt as root;
from std.string import length as text_length, upper as uppercase;
function main() -> int {
    print(root(25.0));
    print(text_length("ylang"), uppercase("ylang"));
    return 0;
}
EOF
YLANG_PATH= ./build/ylang build build/imports/std-selective.yl -o build/test-std-selective >/dev/null
./build/test-std-selective > build/std-selective.out
grep -Fqx '5' build/std-selective.out
grep -Fqx '5 YLANG' build/std-selective.out

cat > build/imports/std-module-alias.yl <<'EOF'
import std.math as maths;
function main() -> int {
    print(maths.sqrt(81.0));
    return 0;
}
EOF
YLANG_PATH= ./build/ylang build build/imports/std-module-alias.yl -o build/test-std-module-alias >/dev/null
./build/test-std-module-alias > build/std-module-alias.out
grep -Fqx '9' build/std-module-alias.out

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

cat > build/imports/std-http-env-terminal.yl <<'EOF'
import std.http;
import std.env;
import std.terminal;
function main() -> int { return 0; }
EOF
YLANG_PATH= ./build/ylang check build/imports/std-http-env-terminal.yl >/dev/null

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

# Ownership in structs, globals and arrays is rejected until their cleanup rules exist.
for fixture in owned-string-struct-field owned-string-global owned-string-array; do
    if ./build/ylang check "tests/$fixture.yl" > "build/$fixture.out" 2>&1; then
        echo "FAIL: YLang accepted unsupported owned_string storage in $fixture" >&2
        exit 1
    fi
    grep -q 'E2118' "build/$fixture.out"
done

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


# Global help/version subcommands must match their option aliases.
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

# A standalone build that omits Makefile's -DYLANG_VERSION must still report
# the same stable version as VERSION instead of an obsolete hard-coded value.
fallback_version="$("${CC:-gcc}" -E -dM -Iinclude src/main.c | awk '$2 == "YLANG_VERSION" { gsub(/"/, "", $3); print $3; exit }')"
if [ "$fallback_version" != "$(cat VERSION)" ]; then
    echo "FAIL: standalone compiler version fallback is $fallback_version, expected $(cat VERSION)" >&2
    exit 1
fi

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
    printf 'fn int main() {\\n    let value: %s = 0;\\n    return 0;\\n}\\n' "$type" \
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
 build/std-selective.out
grep -q '^5 YLANG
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

# Ownership in structs, globals and arrays is rejected until their cleanup rules exist.
for fixture in owned-string-struct-field owned-string-global owned-string-array; do
    if ./build/ylang check "tests/$fixture.yl" > "build/$fixture.out" 2>&1; then
        echo "FAIL: YLang accepted unsupported owned_string storage in $fixture" >&2
        exit 1
    fi
    grep -q 'E2118' "build/$fixture.out"
done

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


# Global help/version subcommands must match their option aliases.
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

# A standalone build that omits Makefile's -DYLANG_VERSION must still report
# the same stable version as VERSION instead of an obsolete hard-coded value.
fallback_version="$("${CC:-gcc}" -E -dM -Iinclude src/main.c | awk '$2 == "YLANG_VERSION" { gsub(/"/, "", $3); print $3; exit }')"
if [ "$fallback_version" != "$(cat VERSION)" ]; then
    echo "FAIL: standalone compiler version fallback is $fallback_version, expected $(cat VERSION)" >&2
    exit 1
fi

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
    printf 'fn int main() {\\n    let value: %s = 0;\\n    return 0;\\n}\\n' "$type" \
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
 build/std-selective.out

cat > build/imports/std-module-alias.yl <<'EOF'
import std.math as maths;
function main() -> int {
    print(maths.sqrt(81.0));
    return 0;
}
EOF
YLANG_PATH= ./build/ylang build build/imports/std-module-alias.yl -o build/test-std-module-alias >/dev/null
./build/test-std-module-alias > build/std-module-alias.out
grep -q '^9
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

# Ownership in structs, globals and arrays is rejected until their cleanup rules exist.
for fixture in owned-string-struct-field owned-string-global owned-string-array; do
    if ./build/ylang check "tests/$fixture.yl" > "build/$fixture.out" 2>&1; then
        echo "FAIL: YLang accepted unsupported owned_string storage in $fixture" >&2
        exit 1
    fi
    grep -q 'E2118' "build/$fixture.out"
done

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


# Global help/version subcommands must match their option aliases.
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

# A standalone build that omits Makefile's -DYLANG_VERSION must still report
# the same stable version as VERSION instead of an obsolete hard-coded value.
fallback_version="$("${CC:-gcc}" -E -dM -Iinclude src/main.c | awk '$2 == "YLANG_VERSION" { gsub(/"/, "", $3); print $3; exit }')"
if [ "$fallback_version" != "$(cat VERSION)" ]; then
    echo "FAIL: standalone compiler version fallback is $fallback_version, expected $(cat VERSION)" >&2
    exit 1
fi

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
    printf 'fn int main() {\\n    let value: %s = 0;\\n    return 0;\\n}\\n' "$type" \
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
 build/std-module-alias.out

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
grep -q '^true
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

# Ownership in structs, globals and arrays is rejected until their cleanup rules exist.
for fixture in owned-string-struct-field owned-string-global owned-string-array; do
    if ./build/ylang check "tests/$fixture.yl" > "build/$fixture.out" 2>&1; then
        echo "FAIL: YLang accepted unsupported owned_string storage in $fixture" >&2
        exit 1
    fi
    grep -q 'E2118' "build/$fixture.out"
done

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


# Global help/version subcommands must match their option aliases.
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

# A standalone build that omits Makefile's -DYLANG_VERSION must still report
# the same stable version as VERSION instead of an obsolete hard-coded value.
fallback_version="$("${CC:-gcc}" -E -dM -Iinclude src/main.c | awk '$2 == "YLANG_VERSION" { gsub(/"/, "", $3); print $3; exit }')"
if [ "$fallback_version" != "$(cat VERSION)" ]; then
    echo "FAIL: standalone compiler version fallback is $fallback_version, expected $(cat VERSION)" >&2
    exit 1
fi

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
    printf 'fn int main() {\\n    let value: %s = 0;\\n    return 0;\\n}\\n' "$type" \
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
 build/std-io-json.out
grep -q 'file.txt' build/std-io-json.out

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

# Ownership in structs, globals and arrays is rejected until their cleanup rules exist.
for fixture in owned-string-struct-field owned-string-global owned-string-array; do
    if ./build/ylang check "tests/$fixture.yl" > "build/$fixture.out" 2>&1; then
        echo "FAIL: YLang accepted unsupported owned_string storage in $fixture" >&2
        exit 1
    fi
    grep -q 'E2118' "build/$fixture.out"
done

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


# Global help/version subcommands must match their option aliases.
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

# A standalone build that omits Makefile's -DYLANG_VERSION must still report
# the same stable version as VERSION instead of an obsolete hard-coded value.
fallback_version="$("${CC:-gcc}" -E -dM -Iinclude src/main.c | awk '$2 == "YLANG_VERSION" { gsub(/"/, "", $3); print $3; exit }')"
if [ "$fallback_version" != "$(cat VERSION)" ]; then
    echo "FAIL: standalone compiler version fallback is $fallback_version, expected $(cat VERSION)" >&2
    exit 1
fi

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
    printf 'fn int main() {\\n    let value: %s = 0;\\n    return 0;\\n}\\n' "$type" \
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
