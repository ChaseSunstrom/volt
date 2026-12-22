// what a comptime fn gives has its type: arithmetic on it wraps, and overflows, as that type's does,
// though it still becomes another type that holds it, as a literal does
use std::io;
use std::math;

comptime fn top() -> i32 {
    return 2147483647;
}
comptime fn five() -> i64 {
    return 5;
}
comptime fn full() -> u8 {
    return 255;
}

fn main() -> void {
    val wrapped = top() +% 1;
    std::println("{} {}", wrapped, i32::max_value() +% 1);
    val six = five() + 1;
    val seven = 2 + five();
    std::println("{} {}", @sizeof(@typeof(six)), @sizeof(@typeof(seven)));
    std::println("{} {} {}", full() +% 1, full() *% 2, full() - 5);
    val wide = full() + five(); // the wider of the two
    std::println("{} {}", wide, @sizeof(@typeof(wide)));
    val small: u8 = five() * 3;
    val real: f64 = five();
    var n: u64 = 40;
    n += five();
    std::println("{} {} {}", small, real, n);
    comptime val k: u16 = 65535;
    std::println("{} {}", k +% 2, -five());
    std::println("{}", u128::max_value() +% 3);
}
// expect: -2147483648 -2147483648
// expect: 8 8
// expect: 0 254 250
// expect: 260 8
// expect: 15 5 45
// expect: 1 -5
// expect: 2
