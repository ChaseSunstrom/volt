use std::io;
// a literal converts to an f32 or f16 once, and what's folded at compile time is what run time gives
// (an int went to an f64 first, then to the f32: 9007199791611905 rounded down; and an f32 constant
// kept its f64's digits until the end)
val WHOLE: f32 = 9007199791611905;
val CAST: f32 = @cast<f32>(9007199791611905);
val N: i64 = 9007199791611905;
val OF_N: f32 = @cast<f32>(N);
val HALF: f16 = 4098.0001;      // just past halfway between 4096 and 4100
val HALF_CAST: f16 = @cast<f16>(2049.00000000000001);
val POINT: f32 = 1.000000059604644775390625000001; // an f64 has it on the halfway point
val ALL: u128 = 340282366920938463463374607431768211455;
val OF_ALL: f64 = @cast<f64>(ALL);

val X: f32 = 0.1;
val WIDE: f64 = X;
val SUM: f32 = X + 0.2;
val PRODUCT: f64 = X * X;
val LOST: f32 = 16777216.0 + X;
val H: f16 = 0.1;
val H3: f16 = H * 3.0;
val H_WIDE: f128 = H;
val SAME: bool = X == 0.1;

fn bits(x: f32) -> u32 {
    return @bitcast<u32>(x);
}

fn main() -> void {
    var n: i64 = 9007199791611905;
    val a: f32 = 9007199791611905;
    std::println("{} {} {} {} {} {}", bits(WHOLE), bits(CAST), bits(OF_N), bits(a), bits(9007199791611905 as f32), bits(@cast<f32>(n)));
    val h: f16 = 4098.0001;
    std::println("{:.0} {:.0} {:.0} {:.0}", HALF, h, HALF_CAST, @cast<f16>(2049.00000000000001));
    val p: f32 = 1.000000059604644775390625000001;
    std::println("{} {} {}", bits(POINT), bits(p), bits(1.000000059604644775390625000001 as f32));
    var all = ALL;
    std::println("{} {}", OF_ALL, @cast<f64>(all));

    var x: f32 = 0.1;
    var y: f16 = 0.1;
    val wide: f64 = x;
    val product: f64 = x * x;
    val h3: f16 = y * 3.0;
    val h_wide: f128 = y;
    std::println("{} {} {} {} {} {} {}", WIDE, SUM, PRODUCT, LOST, H3, H_WIDE, SAME);
    std::println("{} {} {} {} {} {} {}", wide, x + 0.2, product, 16777216.0 + x, h3, h_wide, x == 0.1);
}
// expect: 1509949441 1509949441 1509949441 1509949441 1509949441 1509949441
// expect: 4100 4100 2050 2050
// expect: 1065353217 1065353217 1065353217
// expect: 3.402823669209385e+38 3.402823669209385e+38
// expect: 0.10000000149011612 0.3 0.010000000707805157 16777216 0.2998 0.0999755859375 true
// expect: 0.10000000149011612 0.3 0.010000000707805157 16777216 0.2998 0.0999755859375 true
