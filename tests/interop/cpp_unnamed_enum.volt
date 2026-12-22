// an unnamed C++ enum's names are integer constants: beside what's in their namespace, and a class's
// by its name (ring::N). A header reads the same through C's import and C++'s
use std::io;
use { "cpp_unnamed_enum.h" } as c;
use { "cpp_unnamed_enum.hpp" } as cpp;

val DOUBLE: i32 = cpp::LIMIT * 2;
struct page {
    line: u8[cpp::ring::N];
}

// the type C's import and C++'s give a constant
fn kind(x: i32) -> str { return "i32"; }
fn kind(x: u32) -> str { return "u32"; }
fn kind(x: i64) -> str { return "i64"; }
fn kind(x: u64) -> str { return "u64"; }

fn main() -> void {
    std::println("{} {} {} {} {}", cpp::LIMIT, cpp::NEXT, cpp::BELOW, cpp::HIGH, cpp::WIDE);
    std::println("{} {}", cpp::LEAST, cpp::TOP);
    std::println("{} {} {} {} {} {}", c::LIMIT == cpp::LIMIT, c::BELOW == cpp::BELOW, c::HIGH == cpp::HIGH, c::WIDE == cpp::WIDE, c::LEAST == cpp::LEAST, c::TOP == cpp::TOP);
    std::println("{} {} {} {} {}", kind(c::LIMIT), kind(c::HIGH), kind(c::LOW), kind(c::WIDE), kind(c::TOP));
    std::println("{} {} {} {} {}", kind(cpp::LIMIT), kind(cpp::HIGH), kind(cpp::LOW), kind(cpp::WIDE), kind(cpp::TOP));
    std::println("{} {} {} {} {} {}", cpp::net::PORT, cpp::net::MASK, cpp::net::REVISION, cpp::net::deep::TTL, cpp::net::deep::MAX_TTL, cpp::LINKED);
    val r = cpp::make_ring();
    var sum: i32 = 0;
    for (i) in 0..cpp::ring::N {
        sum += r.at[i];
    }
    val p: page = { line: { 1, 2, 3, 4 } };
    std::println("{} {} {} {} {}", cpp::ring::N, r.at[cpp::ring::LAST], cpp::ring::size(), sum, p.line.len);
    val g = cpp::geo::grid::new();
    std::println("{} {} {} {} {}", cpp::geo::grid::ROWS, cpp::geo::grid::FAR, cpp::geo::grid::off, cpp::geo::grid_cell::SIZE, g.cell_at(cpp::geo::grid::ROWS - 1));
    val m: cpp::color = cpp::GREEN;
    std::println("{} {} {}", cpp::next(m) == cpp::color::RED, cpp::power::ON == cpp::ON, DOUBLE);
    std::println("{} {} {}", cpp::val_, cpp::thrice, cpp::twice(4));
}
