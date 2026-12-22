// f16 to and from i128 and u128, whose calls (__fixunshfti, __floattihf) only libgcc has: they link
// with LLVM's runtime library too, in release builds as well, and saturate and round as others do.
// An int past an f16's range is infinity, a power of two as well
use std::io;

fn wide(x: f16) -> void {
    std::println("{} {} {}", @cast<i128>(x), @cast<u128>(x), @cast<i100>(x));
}

fn narrow(x: i128, y: u128) -> void {
    std::println("{} {}", @cast<f16>(x), @cast<f16>(y));
}

fn main() -> void {
    // (known only as the program runs)
    val one = @cast<i128>(std::process::arg_count());
    val f = @cast<f16>(@cast<i32>(one));
    wide(f * 1234.5);
    wide(f * -7.9);
    wide(f * 65504.0);
    val big = f * 65504.0 * 2.0;
    wide(big);
    wide(-big);
    wide(big - big);
    narrow(one * 2049, 2051);
    narrow(one * -65504, @cast<u128>(one) * 65519);
    narrow(one * 65520, @cast<u128>(one) * 65520);
    narrow(-one << 100, @cast<u128>(one) << 127);
    narrow(-one, 0);
    val n = @cast<u32>(one);
    std::println("{} {} {}", @cast<f16>(n << 17), @cast<f16>(-@cast<i64>(n << 20)), @cast<f16>(@cast<u16>(n) << 15));
}
// expect: 1234 1234 1234
// expect: -7 0 -7
// expect: 65504 65504 65504
// expect: 170141183460469231731687303715884105727 340282366920938463463374607431768211455 633825300114114700748351602687
// expect: -170141183460469231731687303715884105728 0 -633825300114114700748351602688
// expect: 0 0 0
// expect: 2048 2052
// expect: -65500 65500
// expect: inf inf
// expect: -inf inf
// expect: -1 0
// expect: inf -inf 32770
