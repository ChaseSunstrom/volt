// a float literal past its type's maximum is infinity, which is worth saying: once, wherever it is
use std::io;
use std::math;

fn f() -> f32 { return 1e39; }
fn g() -> f16 { return -65520.0; }
<T: type>
fn twice(x: T) -> f64 { return 1e999; }
val c: f64[2] = { 1.0, 1e309 };
comptime val k = 1e310;

fn main() -> void {
    val x = 1e400;
    val y: f128 = 1e400; // (an f128 holds this one)
    val z: f128 = 1e5000;
    std::println("{} {} {} {} {} {}", f(), g(), twice(1), twice(true), c[1], k);
    std::println("{} {} {}", x, y == z, std::math::INF); // (nor is one that says so)
}
