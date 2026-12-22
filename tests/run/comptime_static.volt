// a type's own fns, T::name(), run at compile time: a comptime one gives a global its value
// (i32::max_value()), and code already running then calls any
use std::io;
use std::math;

struct size {
    w: i32;
    h: i32;
}
attach comptime fn small(static this: size) -> size {
    return { w: 1, h: 2 };
}
attach fn square(static this: size, n: i32) -> size {
    return { w: n, h: n };
}

val TOP: i32 = i32::max_value();
val NEXT: i64 = i32::max_value() as i64 + 1;
val LOW: i64 = i64::min_value();
val WIDE: u128 = u128::max_value();
val SMALL: size = size::small();
val LIMITS: i8[2] = { i8::min_value(), i8::max_value() };

comptime fn area(n: i32) -> i32 {
    val s = size::square(n);
    return s.w * s.h;
}

<T: type>
comptime fn room(used: T) -> T {
    return T::max_value() - used;
}

<T: type>
fn is_top(x: T) -> bool {
    return x == T::max_value();
}

fn main() -> void {
    std::println("{} {} {} {}", TOP, NEXT, LOW, WIDE);
    std::println("{} {} {}", SMALL.w, SMALL.h, LIMITS);
    val left: u8 = 250;
    comptime val most = u8::max_value();
    val xs: i32[u8::max_value()] = { 0; 255 };
    std::println("{} {} {} {}", area(4), room<u8>(250), most, xs.len);
    std::println("{} {} {}", is_top(left), is_top(TOP), i128::min_value());
    std::println("{} {}", size::small().h, size::square(left as i32).w);
}
// expect: 2147483647 2147483648 -9223372036854775808 340282366920938463463374607431768211455
// expect: 1 2 { -128, 127 }
// expect: 16 5 255 255
// expect: false true -170141183460469231731687303715884105728
// expect: 2 250
