// two C headers with macros of the same names: a place, a call, a function-like one, which C reads
// when they're used, a type, another variable's name. Each import has its own header's, whichever
// comes last; and a member called by a Volt word (in_) changes no other header's names.
// tests/run/c_same_macros_c.volt runs it through the C backend
use std::io;
use { "c_same_macros_a.h" } as a;
use { "c_same_macros_b.h" } as b;

fn main() -> void {
    a::CURRENT = 5;
    std::println("{} {}", a::CURRENT, b::CURRENT);
    b::CURRENT = 7.5;
    std::println("{} {}", a::CURRENT, b::CURRENT);
    std::println("{} {}", *a::STREAM, *b::STREAM);
    val n: i32 = 4;
    std::println("{} {}", a::SCALED(n), b::SCALED(n));
    std::println("{} {} {} {}", @sizeof(a::REAL), @sizeof(b::REAL), a::CHOSEN, b::CHOSEN);
    var s: a::span_of = { in_: 1, match_: 2 };
    s.in_ += 3;
    val h: b::has_in_ = { in_: 9 };
    std::println("{} {} {}", a::span_total(&s), b::match_(4), b::in_of(&h));
}
// expect: 5 2.5
// expect: 5 7.5
// expect: 20 60
// expect: 8 1004
// expect: 4 8 1 2
// expect: 42 5 9
