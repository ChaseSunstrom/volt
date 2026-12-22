// C macros that make a struct or are a statement expression, called with a variable: what only a C
// function can have. tests/run/c_struct_macros_c.volt runs it through the C backend
use std::io;
use { "c_struct_macros.h" } as c;

fn calls(n: i32) -> void {
    val q = c::PAIR(n, 2);
    val p = c::PT(n, 2);
    std::println("{} {} {} {}", q.x, q.y, p.x, p.y);
    std::println("{} {} {}", c::FIRST(n), c::SUM(n), c::SQUARE(n));
    std::println("{} {} {}", c::TWICE(n), c::BIGGER(n, 5), c::BIGGER(1.5, @cast<f64>(n)));
    var total = n;
    c::ADD_TO(&total, n);
    val s = c::LETTER(n + 70) ?? return;
    val k = c::KEPT(n) ?? return;
    std::println("{} {} {}", total, s[0], *k);
    c::free(@cast<void*>(s));
}

fn main() -> void {
    calls(4);
    calls(7);
    std::println("{} {}", c::PAIR(1, 2).y, c::TWICE(4));
    std::println("{} {} {} {}", c::NOW.x, c::NOW.y, c::COUNTED, c::LEVEL);
    c::LEVEL = 9;
    std::println("{} {} {}", c::NOW.x, c::LEVEL, (c::NAME ?? return)[0]);
}
// expect: 4 2 4 2
// expect: 4 6 16
// expect: 8 5 4
// expect: 8 74 4
// expect: 7 2 7 2
// expect: 7 9 49
// expect: 14 7 7
// expect: 14 77 7
// expect: 2 8
// expect: 5 2 4 5
// expect: 9 9 111
