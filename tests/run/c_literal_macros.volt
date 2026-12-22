// macros with compound literals in them: a pointer to constant ones stays good
// after the C function that reads the macro returns, as does a value made with one.
// tests/fail/c_literal_macros.volt has those that don't. tests/run/c_literal_macros_c.volt runs it
// through the C backend
use std::io;
use { "c_literal_macros.h" } as c;

// (writes where a returned function's memory was)
fn over(n: usize) -> i32 {
    var pad: i32[64] = {};
    pad[n] = 9;
    return pad[n] + 1;
}

fn main() -> void {
    val o = c::DEFAULT_OPTS;
    val p = c::PINS;
    val s = c::NAMES;
    std::println("{}", over(9));
    std::println("{} {} {}", o->level, o->name ?? "?", c::opts_level(c::DEFAULT_OPTS));
    std::println("{} {} {} {}", p[0], p[1], p[2], s[1] ?? "?");
    std::println("{} {} {}", c::ORIGIN.x, c::ORIGIN_Y, c::FIVE);
    val n: i32 = 1;
    std::println("{} {}", c::SWAPPED.x, c::SWAPPED_BY(n).y);
    std::println("{} {}", c::SECOND->level, c::CONFIG.n);
}
// expect: 10
// expect: 7 seven 7
// expect: 4 5 6 y
// expect: 1 2 5
// expect: 4 3
// expect: 2 4
