// the ends of the number types, as literals: i128's minimum, which has no other spelling, and the
// largest of each float, with what still rounds to it
use std::io;

val LOWEST: i128 = -170141183460469231731687303715884105728;

fn f(a: i32 = f(1), b: i32 = 2) -> i32 { // (a's default gives a, so it ends)
    return a * 10 + b;
}

fn main() -> void {
    val low: i128 = -170141183460469231731687303715884105728;
    comptime val known = -170141183460469231731687303715884105728;
    val again: i128 = known;
    std::println("{} {} {}", low, low == LOWEST, low == again);
    val a: f32 = 3.4028235e38;
    val b: f16 = 65504.0;
    val c: f16 = -65519.0;
    val d = 1.7976931348623157e308;
    val e: f128 = 1e4000;
    std::println("{} {} {} {} {}", a, b, c, d, e > 1e3999);
    var yes = true;
    val g = @cast<f128>(if (yes) @cast<i64>(-5) else @cast<i64>(1));
    std::println("{} {} {}", @cast<i32>(g), @cast<i32>(!yes), @cast<i32>((!yes)));
    std::println("{} {}", f(), f(3));
}
// expect: -170141183460469231731687303715884105728 true true
// expect: 3.4028235e+38 65504 -65504 1.7976931348623157e+308 true
// expect: -5 0 0
// expect: 122 32
