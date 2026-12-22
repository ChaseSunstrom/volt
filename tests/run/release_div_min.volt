// release: the smallest value of a signed type divided by -1 wraps to itself with remainder 0, as the
// other operators wrap (a debug build stops the program); C and LLVM leave it undefined: it printed
// garbage or ended with SIGFPE. An odd width wraps at its own width
use std::io;

<T: type>
@attributes([@noinline])
fn show(a: T, b: T) -> void {
    std::println("{} {}", a / b, a % b);
}

fn main() -> void {
    show<i8>(-128, -1);
    show<i32>(-2147483648, -1);
    show<i64>(-9223372036854775808, -1);
    show<i128>(@cast<i128>(1) << 127, -1);
    show<i7>(-64, -1);
    show<i24>(-8388608, -1);
    show<i32>(-7, 2);
    show<i32>(-7, -1);
    var x: i32 = -2147483648;
    x /= -1;
    std::println("{} {}", x, x / 10);
}
// flags: --release
// expect: -128 0
// expect: -2147483648 0
// expect: -9223372036854775808 0
// expect: -170141183460469231731687303715884105728 0
// expect: -64 0
// expect: -8388608 0
// expect: -3 -1
// expect: 7 0
// expect: -2147483648 -214748364
