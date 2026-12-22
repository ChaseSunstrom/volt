// a macro that depends on the compiler has $CC's value, not clang's, which reads the header for Volt;
// and a header's const numbers are constants
use std::io;
use { "c_cc_macros.h" } as c;

fn main() -> void {
    std::println("{} {}", c::LIB_HAS_NEW as i32 == c::c_has_new(), c::WHO_AM_I == c::c_who());
    val n: i32 = 5;
    std::println("{} {}", c::WHO(n) == c::c_who_with(5), c::NOTED as i32 == c::c_note(0));
    std::println("{}", c::THIRD);
    val a: i32[c::LAST] = {};
    std::println("{} {} {} {}", c::LIMIT == c::c_limit(), c::AFTER, a.len, c::SMALL);
}
// expect: true true
// expect: true true
// expect: 1.5
// expect: true 14 9 44
