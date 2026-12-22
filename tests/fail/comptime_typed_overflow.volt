// arithmetic on a comptime fn's value overflows where its type does, and says so at compile time
use std::math;

comptime fn full() -> u8 {
    return 255;
}
fn over() -> void {
    val a = i32::max_value() + 1;
}
fn over_small() -> void {
    val b: i32 = full() + 1;
}
fn negated() -> void {
    val c = -i32::min_value();
}
fn main() -> void {
    over();
    over_small();
    negated();
}
// error: 2147483648 doesn't fit in i32
// error: 256 doesn't fit in u8
