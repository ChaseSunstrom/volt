// a float past an int's range, cast to it, gives the end of the range it's past, and a NaN gives 0:
// the same in every build, from every float, at compile time too (C and LLVM leave it undefined: the
// backends differed, and an optimized build printed whatever was in memory). In range it rounds
// toward zero
use std::io;

<F: type>
@attributes([@noinline])
fn show(x: F) -> void {
    std::println("{} {} {} {}", @cast<i8>(x), @cast<u8>(x), @cast<i32>(x), @cast<u32>(x));
    std::println("{} {} {} {}", @cast<i64>(x), @cast<u64>(x), @cast<i128>(x), @cast<u128>(x));
    std::println("{} {} {} {}", @cast<i7>(x), @cast<u3>(x), @cast<u24>(x), @cast<i100>(x));
}

val BIG: u8 = @cast<u8>(300.7);
val DEEP: i7 = @cast<i7>(-1.0e30);
val ONE: i32 = @cast<i32>(1.9);

fn main() -> void {
    show<f64>(1.0e40);
    show<f64>(-1.0e40);
    show<f32>(-2.9);
    show<f16>(300.0);
    show<f128>(3.0e9);
    val zero: f64 = 0.0;
    show<f64>(zero / zero);
    show<f128>(@cast<f128>(zero / zero));
    std::println("{} {} {}", BIG, DEEP, ONE);
    comptime val high = @cast<u8>(300.7);
    comptime val low = @cast<i7>(-1.0e30);
    comptime val quad = @cast<u24>(@cast<f128>(1.0e30));
    std::println("{} {} {}", high, low, quad);
}
// expect: 127 255 2147483647 4294967295
// expect: 9223372036854775807 18446744073709551615 170141183460469231731687303715884105727 340282366920938463463374607431768211455
// expect: 63 7 16777215 633825300114114700748351602687
// expect: -128 0 -2147483648 0
// expect: -9223372036854775808 0 -170141183460469231731687303715884105728 0
// expect: -64 0 0 -633825300114114700748351602688
// expect: -2 0 -2 0
// expect: -2 0 -2 0
// expect: -2 0 0 -2
// expect: 127 255 300 300
// expect: 300 300 300 300
// expect: 63 7 300 300
// expect: 127 255 2147483647 3000000000
// expect: 3000000000 3000000000 3000000000 3000000000
// expect: 63 7 16777215 3000000000
// expect: 0 0 0 0
// expect: 0 0 0 0
// expect: 0 0 0 0
// expect: 0 0 0 0
// expect: 0 0 0 0
// expect: 0 0 0 0
// expect: 255 -64 1
// expect: 255 -64 16777215
