// each float operation rounds to its type before the next one, in both backends: C computes f16 in
// float (gcc and clang kept the extra digits through an expression, so 300 * 300 * 0.01 was 900
// instead of infinite), and f32's % in double. a * b + c rounds twice too, on a CPU with an
// instruction rounding it once (arm64's fmadd)
use std::io;

@attributes([@noinline])
fn half(a: f16, b: f16, c: f16) -> void {
    std::println("{} {} {} {}", a * b * c, a + b + c, a * b == c, a / b * b);
    val wide: f32 = a * b;
    std::println("{}", wide);
}

@attributes([@noinline])
fn single(a: f32, b: f32, c: f32) -> void {
    std::println("{} {}", a % b * c + 1.0, a * a - c);
}

@attributes([@noinline])
fn double(a: f64, b: f64) -> f64 { return a * a - b; }

fn main() -> void {
    half(300.0, 300.0, 0.01);
    half(2048.0, 1.0, 1.0);
    half(1.1, 1.1, 1.209);
    single(16777215.0, 16777216.0, 16777215.0);
    val x: f64 = 1.0 + 1.0 / 134217728.0;
    std::println("{}", double(x, x * x));
}
// expect: inf 600 false 300
// expect: inf
// expect: 2048 2048 false 2048
// expect: 2048
// expect: 1.4619140625 3.408203125 true 1.099609375
// expect: 1.2089844
// expect: 281474940000000 281474930000000
// expect: 0
