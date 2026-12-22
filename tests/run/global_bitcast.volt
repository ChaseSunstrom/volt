// @bitcast between numbers in a global's initializer is worked out at compile time
use std::io;

val ONE: u32 = 0x3f800000;
var one: f32 = @bitcast<f32>(ONE);
val bits: u32 = @bitcast<u32>(@cast<f32>(-2.5));
val wrapped: i32 = @bitcast<i32>(@cast<u32>(4294967295));
val back: u32 = @bitcast<u32>(wrapped);
val zero: u64 = @bitcast<u64>(@cast<f64>(-0.0));
val tiny: f64 = @bitcast<f64>(@cast<u64>(1));
val third: u32 = @bitcast<u32>(@cast<f32>(0.1));
val half: f16 = @bitcast<f16>(@cast<u16>(0x3800));
val half_bits: u16 = @bitcast<u16>(@cast<f16>(0.1));
val quad: u128 = @bitcast<u128>(@cast<f128>(1.0));
val nan: f32 = @bitcast<f32>(@cast<u32>(0x7fc00000));
val inf: f64 = @bitcast<f64>(@cast<u64>(0x7ff0000000000000));

struct pair {
    a: f32 = @bitcast<f32>(ONE);
    b: i32 = 2;
}
var p: pair = {};
var q: f32[2] = { @bitcast<f32>(ONE), 2.0 };
comptime val c = @bitcast<u32>(@cast<f32>(1.0));

// the same, when the program runs
fn run(x: f32, y: f16) -> (u32, u16) {
    return (@bitcast<u32>(x), @bitcast<u16>(y));
}

fn main() -> void {
    std::println("{} {} {} {} {}", one, bits, wrapped, back, zero);
    std::println("{} {} {} {}", tiny == 5e-324, third, half, half_bits);
    std::println("{} {} {}", quad == @bitcast<u128>(@cast<f128>(1.0)), nan != nan, inf);
    std::println("{} {} {} {}", p.a, q[0], c, run(0.1, 0.1));
}
// expect: 1 3223322624 -1 4294967295 9223372036854775808
// expect: true 1036831949 0.5 11878
// expect: true true inf
// expect: 1 1 1065353216 (1036831949, 11878)
