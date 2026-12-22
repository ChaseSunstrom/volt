// an integer literal where a float is wanted, past what 64 bits hold: the C backend wrote its low 64
// bits (100000000000000000000000 was 2.0037642052068966e+17)
use std::io;

val BIG: f64 = 100000000000000000000000;
val POW: f64 = 18446744073709551616;
val LOW: f64 = -36893488147419103232;

fn main() -> void {
    val a: f64 = 170141183460469231731687303715884105727;
    val b: f32 = -100000000000000000000;
    val c: f128 = 18446744073709551617;
    std::println("{} {} {}", BIG, POW, LOW);
    std::println("{} {} {}", a, b, @cast<u128>(c));
}
// expect: 1e+23 1.8446744073709552e+19 -3.6893488147419103e+19
// expect: 1.7014118346046923e+38 -1e+20 18446744073709551617
