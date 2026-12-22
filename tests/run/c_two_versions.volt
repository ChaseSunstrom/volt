// two C headers with macros of the same names: each import has its own header's values
use std::io;
use { "c_two_versions_a.h" } as a;
use { "c_two_versions_b.h" } as b;

fn main() -> void {
    std::println("{} {} {}", a::VERSION, a::TITLE, a::LEVEL);
    std::println("{} {} {}", b::VERSION, b::TITLE, b::LEVEL);
}
// expect: 1 one 1
// expect: 2 two 1.5
