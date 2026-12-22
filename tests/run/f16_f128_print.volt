use std::io;
use std::fmt;
// an f16 and an f128 print the shortest digits that read back as the same value in their own type, as
// f32 and f64 do (both went through an f64: 0.1 was 0.0999755859375 and 0.1's f64 digits)
struct pair {
    h: f16;
    q: f128;
}

fn q_bits(x: f128) -> u128 {
    return @bitcast<u128>(x);
}

fn main() -> void {
    val h: f16 = 0.1;
    val q: f128 = 0.1;
    std::println("{} {} {} {}", h, q, 1.0 as f16 / 3.0, 1.0 as f128 / 3.0);
    // a value that came by way of an f64 has more digits than 0.1
    std::println("{} {}", @cast<f128>(0.1 as f64), @cast<f128>(h));
    // the edges: the largest, the smallest normal, the smallest, a power of 2 and the ones around it
    std::println("{} {} {} {}", 65504.0 as f16, 6.103515625e-5 as f16, 5.9604644775390625e-8 as f16, 1024.0 as f16);
    std::println("{} {} {}", 1.18973149535723176508575932662800702e4932 as f128, 3.36210314311209350626267781732175260e-4932 as f128, 6.4751751194380251109244389582276465e-4966 as f128);
    val one = q_bits(1.0);
    std::println("{} {} {}", @bitcast<f128>(one - 1), @bitcast<f128>(one), @bitcast<f128>(one + 1));
    std::println("{} {} {} {}", 1e22 as f128, 123456789012345678901.0 as f128, 1e-5 as f128, 0.0001 as f128);
    val zero: f128 = 0.0;
    val hz: f16 = 0.0;
    std::println("{} {} {} {} {} {} {} {}", -zero, 1.0 / zero, -1.0 / zero, zero / zero, -hz, 1.0 / hz, -1.0 / hz, hz / hz);

    // a precision writes the exact value's digits, ties to even
    std::println("{:.3} {:.0} {:.20} {:.0} {:.0} {:.1}", h, 65504.0 as f16, h, 2.5 as f16, 3.5 as f16, 0.25 as f16);
    std::println("{:.3} {:.0} {:.40} {:.0} {:.0} {:.1}", q, 1e30 as f128, q, 2.5 as f128, 3.5 as f128, 0.25 as f128);
    std::println("{:.2} {:.2} {:.3e} {:.0e}", 99.996 as f128, 0.996 as f128, 9.9996 as f128, 9.5 as f128);
    std::println("{:e} {:E} {:.3e} {:e} {:E} {:.33e}", h, h, h, q, q, q);

    // width, fill, sign and zeros
    std::println("[{:8}] [{:<8}] [{:^8}] [{:08}] [{:+}] [{:*>8.2}] [{:+08.2}]", h, h, h, -h, h, h, h);
    std::println("[{:8}] [{:<8}] [{:^8}] [{:08}] [{:+}] [{:*>8.2}] [{:+08.2}]", q, q, q, -q, q, q, q);
    std::println("[{:6}] [{:<6}] [{:06}] [{:+}] [{:^7.2}]", zero / zero, 1.0 / zero, -1.0 / zero, 1.0 / zero, 1.0 / hz);

    // the same in a string, a struct, an array, an optional
    val s = std::format("{}|{}|{:.4}", h, q, q);
    std::println("{} {}", s, { h: 0.1, q: 0.1 } as pair);
    val a: f16[3] = { 0.1, 0.2, 0.3 };
    val o: f128? = 0.7;
    std::println("{} {:.2} {}", a, a, o);
}
// expect: 0.1 0.1 0.3333 0.3333333333333333333333333333333333
// expect: 0.1000000000000000055511151231257827 0.0999755859375
// expect: 65500 6.104e-05 6e-08 1024
// expect: 1.189731495357231765085759326628007e+4932 3.3621031431120935062626778173217526e-4932 6e-4966
// expect: 0.9999999999999999999999999999999999 1 1.0000000000000000000000000000000002
// expect: 1e+22 123456789012345678901 1e-05 0.0001
// expect: -0 inf -inf nan -0 inf -inf nan
// expect: 0.100 65504 0.09997558593750000000 2 4 0.2
// expect: 0.100 1000000000000000000000000000000 0.1000000000000000000000000000000000048148 2 4 0.2
// expect: 100.00 1.00 1.000e1 1e1
// expect: 1e-1 1E-1 9.998e-2 1e-1 1E-1 1.000000000000000000000000000000000e-1
// expect: [     0.1] [0.1     ] [  0.1   ] [-00000.1] [+0.1] [****0.10] [+0000.10]
// expect: [     0.1] [0.1     ] [  0.1   ] [-00000.1] [+0.1] [****0.10] [+0000.10]
// expect: [   nan] [inf   ] [-00inf] [+inf] [  inf  ]
// expect: 0.1|0.1|0.1000 pair { h: 0.1, q: 0.1 }
// expect: { 0.1, 0.2, 0.3 } { 0.10, 0.20, 0.30 } 0.7
