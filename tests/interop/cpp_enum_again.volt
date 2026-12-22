// an enumerator repeating another's value: a constant of the first one's, by its own name beside an
// unscoped enum and after the enum's elsewhere
use std::io;
use cpp { "cpp_enum_again.hpp" } as cpp;

fn main() -> void {
    val c = cpp::again::next(cpp::again::color::blue);
    std::println("{} {} {}", c, c == cpp::again::color_first, cpp::again::color_last);
    match (c) {
        .red => { std::println("red of {}", cpp::again::count()); },
        default => { std::println("another"); },
    }
    std::println("{} {}", cpp::again::color::after as i32, cpp::again::usual() == cpp::again::USUAL);
    val l: cpp::again::lamp = { c: cpp::again::color_last, m: cpp::again::lamp_mode_START };
    std::println("{} {}", l.c, l.m);
    std::println("{} {}", cpp::again::size_last(), cpp::again::size::large);
}
