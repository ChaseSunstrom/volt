use std::io;
use std::math;
// std's helpers on f16 and f128, and % at compile time
val REST: f128 = 5.5 % 0.3;
val REST32: f32 = 5.5 % 0.3;
val REST64: f64 = -5.5 % 0.3;

fn main() -> void {
    var h: f16 = -0.0;
    var q: f128 = -0.0;
    // without the sign, as an f32's and an f64's (a -0.0 kept it)
    std::println("{} {} {} {}", std::math::abs(h), std::math::abs(q), std::math::abs(-2.5 as f16), std::math::abs(-2.5 as f128));
    std::println("{} {}", 1.0 / std::math::abs(h), 1.0 / std::math::abs(q));
    std::println("{} {} {} {}", std::math::min(h, 1.0), std::math::max(q, 1.0), std::math::clamp(2.5 as f16, -1.0, 1.0), std::math::clamp(-2.5 as f128, -1.0, 1.0));
    val nan = h / h;
    std::println("{} {} {} {}", std::math::is_nan(nan), std::math::is_nan(q), std::math::is_inf(1.0 / q), std::math::is_finite(q));
    var hs: f16[5] = { 3.5, -1.25, 0.1, 1000, -7 };
    var qs: f128[5] = { 3.5, -1.25, 0.1, 1000, -7 };
    hs[..].sort();
    qs[..].sort();
    std::println("{} {}", hs, qs);
    var f: f128 = 5.5;
    var g: f32 = 5.5;
    var d: f64 = -5.5;
    std::println("{} {} {}", REST, REST32, REST64);
    std::println("{} {} {}", f % 0.3, g % 0.3, d % 0.3);
}
// expect: 0 0 2.5 2.5
// expect: inf inf
// expect: -0 1 1 -1
// expect: true false true true
// expect: { -7, -1.25, 0.1, 3.5, 1000 } { -7, -1.25, 0.1, 3.5, 1000 }
// expect: 0.10000000000000000000000000000000017 0.099999785 -0.1000000000000002
// expect: 0.10000000000000000000000000000000017 0.099999785 -0.1000000000000002
