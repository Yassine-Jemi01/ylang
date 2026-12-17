#[no_mangle]
pub extern "C" fn yffi_rust_add(left: i64, right: i64) -> i64 {
    left + right
}
