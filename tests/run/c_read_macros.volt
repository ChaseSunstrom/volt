// a C header's macros that aren't constants: C reads them each time they're used (errno, a call, a
// pointer), as a place when they're one, and the header's own variables; a type is a type; another
// name of a function calls it. tests/run/c_read_macros_c.volt runs it through the C backend
use std::io;
use { "c_read_macros.h" } as c;

fn main() -> void {
    c::errno = 3;
    c::errno += 1;
    std::println("{}", c::errno);
    val e = &c::errno;
    *e = 9;
    std::println("{} {}", c::errno, c::ORIGIN);
    c::ORIGIN_X = 5;
    std::println("{} {}", c::ORIGIN_AT->x, c::ORIGIN.x);
    std::println("{} {}", c::NEXT_COUNT, c::NEXT_COUNT);
    c::TICK;
    std::println("{}", c::NEXT_COUNT);
    std::println("{} {}", c::A_PT, c::LD_VALUE);
    std::println("{} {}", c::NOTHING == null, c::ANY_FD == null);
    val n: c::ulong_type = 18446744073709551615;
    val p: c::pt_type = { x: 1, y: 1 };
    std::println("{} {}", n, p);
    std::println("{} {}", c::text_length("four"), c::DOUBLED(21));
    std::println("{}", c::conjugate({ re: 1.0, im: 2.0 }).im);
    std::println("{} {}", c::text_length(c::volt_words), c::text_length(c::VOLT_WORDS));
    // the variables a header defines: a constant when C works it out, else read by C
    val four: u8[c::LIMIT] = {};
    std::println("{} {} {} {}", four.len, c::SCALE, c::TITLE, c::NAMES[1] ?? "?");
    c::level += 4;
    std::println("{} {}", c::level, c::here);
}
// expect: 4
// expect: 9 c::pt { x: 1, y: 2 }
// expect: 5 5
// expect: 1 2
// expect: 4
// expect: c::pt { x: 7, y: 8 } 1.5
// expect: true false
// expect: 18446744073709551615 c::pt { x: 1, y: 1 }
// expect: 4 42
// expect: -2
// expect: 5 5
// expect: 8 2.5 title second
// expect: 5 c::pt { x: 3, y: 4 }
