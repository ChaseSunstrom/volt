// release, C backend: two pointers to different types may point at the same memory (a @cast makes
// one), so a write through one is seen through the other. C lets its compiler assume they never
// meet, and gcc and clang did: this printed 1 and 1
use std::io;

@attributes([@noinline])
fn ints(a: i32*, b: f32*) -> i32 {
    *a = 1;
    *b = 2.0;
    return *a;
}

@attributes([@noinline])
fn words(a: u64*, b: f64*) -> u64 {
    *a = 1;
    *b = 1.0;
    return *a;
}

fn main() -> void {
    var x: i32 = 0;
    std::println("{}", ints(&x, @cast<f32*>(&x)));
    var y: u64 = 0;
    std::println("{}", words(&y, @cast<f64*>(&y)));
}
// flags: --release --backend c
// expect: 1073741824
// expect: 4607182418800017408
