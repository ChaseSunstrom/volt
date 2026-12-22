use std::io;
// @cast between a plain enum and a float goes by the enum's number, at run time and at compile time
// (at run time the enum's bytes were read as a float: BLUE was 2.8e-43); a bool, too, at compile time
enum color: u8 { RED = 1, BLUE = 200 }
enum wide: i64 { LOW = -5, HIGH = 5000000000 }
enum plain { A, B, C }

val OF_BLUE: f32 = @cast<f32>(color::BLUE);
val SECOND: plain = @cast<plain>(1.9);
val FROM_BOOL: plain = @cast<plain>(true);
val ONE: f16 = @cast<f16>(true);
val SET: bool = @cast<bool>(plain::C);
val CLEAR: bool = @cast<bool>(-0.0);

fn main() -> void {
    var c = color::BLUE;
    var w = wide::HIGH;
    var p = plain::C;
    var t = true;
    std::println("{} {} {} {}", @cast<f16>(c), @cast<f32>(c), @cast<f64>(c), @cast<f128>(c));
    std::println("{} {} {} {}", @cast<f16>(w), @cast<f64>(w), @cast<f128>(w), @cast<f32>(wide::LOW));
    std::println("{} {} {} {}", @cast<i32>(c), @cast<u64>(w), @cast<bool>(p), @cast<u8>(p));
    var one: f16 = 1.0;
    var two: f128 = 2.9;
    std::println("{} {} {} {}", @cast<color>(one), @cast<plain>(two), @cast<plain>(t), @cast<wide>(-5.5));
    std::println("{} {} {} {} {} {}", OF_BLUE, SECOND, FROM_BOOL, ONE, SET, CLEAR);
    comptime val high: f128 = @cast<f128>(wide::HIGH);
    comptime val b = @cast<plain>(1);
    std::println("{} {}", high, b);
}
// expect: 200 200 200 200
// expect: inf 5000000000 5000000000 -5
// expect: 200 5000000000 true 2
// expect: RED C B LOW
// expect: 200 B B 1 true false
// expect: 5000000000 B
