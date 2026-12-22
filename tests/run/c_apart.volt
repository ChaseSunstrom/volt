// C headers in one program stay apart: a macro, function or member of one, or an accessor Volt makes
// for it, changes nothing of another's or of the program's own names. tests/run/c_apart_c.volt runs
// it through the C backend, which names them all in one C file
use std::io;
use { "c_apart_a.h" } as a;
use { "c_apart_b.h" } as b;
use { "c_apart_c.h" } as c;

struct mine { width: i32; length: i32; }

fn made(tall: i32, height: i32) -> mine {
    return { width: tall, length: height };
}

fn main() -> void {
    var f: a::flags = { more: 2 };
    a::flags_set_on(&f, 1);
    std::println("{} {}", a::flags_get_on(&f), b::flags_get_on());
    var w: a::win = { width: 1, tall: 2 };
    w.tall += 5;
    val l: a::length = 100000;
    std::println("{} {} {} {}", a::win_sum(&w), l, a::width, a::height(2));
    val m = made(3, 4);
    std::println("{} {}", m.width, m.length);
    std::println("{} {} {}", a::COUNT, b::COUNT, c::COUNT);
    val n: i32 = 5;
    std::println("{} {} {}", a::PLUS(n), b::PLUS(n), c::PLUS(n));
    val x: c::box = { width: 2, height: 3 };
    std::println("{} {}", x.height, c::box_area(&x, 4));
    std::println("{} {}", a::strtold("1.5", null) as f64, b::strtold("2.5", null) as f64);
    var d: c::door = {};
    c::door_set_open_(&d, 3);
    std::println("{} {}", c::door_get_open_(&d), c::door_sum(&d, 4));
    std::println("{}", c::both(n, 6).total);
}
// expect: 1 55
// expect: 8 100000 44 6
// expect: 3 4
// expect: 1 100 1
// expect: 6 105 6
// expect: 3 24
// expect: 1.5 2.5
// expect: 3 12
// expect: 6
