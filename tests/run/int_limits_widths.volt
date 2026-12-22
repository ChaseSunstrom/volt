// max_value and min_value of integers whose width isn't their storage's (an i7 is kept in 8 bits),
// and the checked and saturating arithmetic at those limits
use std::io;
use std::math;

fn main() -> void {
    std::println("{} {} {} {}", i1::max_value(), i1::min_value(), i2::max_value(), i2::min_value());
    std::println("{} {} {} {}", i7::max_value(), i7::min_value(), i24::max_value(), i24::min_value());
    std::println("{} {}", i100::max_value(), i100::min_value());
    std::println("{} {} {} {}", u1::max_value(), u3::max_value(), u24::max_value(), u3::min_value());
    std::println("{} {}", i64::max_value(), i64::min_value());
    val top: i7 = 63;
    val low: i7 = -64;
    std::println("{} {} {}", std::saturating_add(top, 1), std::saturating_sub(low, 1), std::saturating_mul(low, top));
    std::println("{} {} {}", std::checked_add(top, 1), std::checked_mul(low, -1), std::checked_div(low, -1));
}
// expect: 0 -1 1 -2
// expect: 63 -64 8388607 -8388608
// expect: 633825300114114700748351602687 -633825300114114700748351602688
// expect: 1 7 16777215 0
// expect: 9223372036854775807 -9223372036854775808
// expect: 63 -64 -64
// expect: null null null
