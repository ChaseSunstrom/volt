// a C header's constants (macros, enumerators): each has the value and the type C gives it, whether
// voltc's parser works it out or libclang does. tests/run/c_constants_c.volt runs it through the C
// backend
use std::io;
use { "c_constants.h" } as c;

<T: type>
fn show(name: str, x: T) -> void {
    std::println("{} {} {}", name, @typeinfo(T).short_name, x);
}

fn main() -> void {
    show("DEC_BIG", c::DEC_BIG);
    show("HEX_BIG", c::HEX_BIG);
    show("HEX_TOP", c::HEX_TOP);
    show("SHIFTED", c::SHIFTED);
    show("BELL", c::BELL);
    show("NUL_CHAR", c::NUL_CHAR);
    show("HIGH_CHAR", c::HIGH_CHAR == c::high_char());
    show("TWO_CHARS", c::TWO_CHARS);
    show("CUT", c::CUT);
    show("CUT_TYPEDEF", c::CUT_TYPEDEF);
    show("TRUNCATED", c::TRUNCATED);
    show("MINUS_ONE_UL", c::MINUS_ONE_UL);
    show("NEGATIVE_BYTE", c::NEGATIVE_BYTE);
    show("THIRD", c::THIRD);
    show("WRAPS", c::WRAPS);
    show("ALL_BITS", c::ALL_BITS);
    show("PICKED", c::PICKED);
    show("SIZED", c::SIZED);
    show("IS_SET", c::IS_SET);
    show("FOURCC", c::FOURCC);
    show("K_NEXT", c::K_NEXT);
    show("K_LAST", c::K_LAST);
    show("INT64_MIN", c::INT64_MIN);
    show("UINT64_MAX", c::UINT64_MAX);
    show("HUGE_VAL", c::HUGE_VAL);
    std::println("{}", c::NAN != c::NAN);
    // (known at compile time: an array's length)
    val a: u8[c::K_NEXT] = {};
    std::println("{}", a.len);
}
// expect: DEC_BIG i64 4294967295
// expect: HEX_BIG u32 4294967295
// expect: HEX_TOP u32 2147483648
// expect: SHIFTED i32 -2147483648
// expect: BELL i32 7
// expect: NUL_CHAR i32 0
// expect: HIGH_CHAR bool true
// expect: TWO_CHARS i32 24930
// expect: CUT u8 44
// expect: CUT_TYPEDEF u8 1
// expect: TRUNCATED i32 3
// expect: MINUS_ONE_UL u64 18446744073709551615
// expect: NEGATIVE_BYTE i8 -56
// expect: THIRD f32 0.33333334
// expect: WRAPS i32 0
// expect: ALL_BITS u32 4294967295
// expect: PICKED i32 121
// expect: SIZED u64 12
// expect: IS_SET bool true
// expect: FOURCC u32 842094158
// expect: K_NEXT kinds 17
// expect: K_LAST kinds 2
// expect: INT64_MIN i64 -9223372036854775808
// expect: UINT64_MAX u64 18446744073709551615
// expect: HUGE_VAL f64 inf
// expect: true
// expect: 17
