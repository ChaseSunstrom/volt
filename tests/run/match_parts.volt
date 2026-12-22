// arms that cover a value in parts need no default: nested variants, tuples, integer ranges that
// meet, null and the rest, and the elements of a slice
use std::io;

enum side {
    L,
    R,
}

enum shape {
    DOT: side,
    LINE: (side, bool),
    MAYBE: i32?,
}

fn nested(x: shape) -> i32 {
    return match (x) {
        .DOT(.L) => 1,
        .DOT(.R) => 2,
        .LINE(.L, true) => 3,
        .LINE(_, false) => 4,
        .LINE(.R, true) => 5,
        .MAYBE(null) => 6,
        .MAYBE(v) => v ?? 0,
    };
}

fn both(a: side, b: side) -> str {
    return match ((a, b)) {
        (.L, .L) => "left",
        (.R, .R) => "right",
        (.L, .R) => "across",
        (.R, .L) => "back",
    };
}

fn bytes(x: u8) -> i32 {
    return match (x) {
        0 => 0,
        1..=127 => 1,
        128..255 => 2,
        255 => 3,
    };
}

fn signed(x: i8) -> i32 {
    return match (x) {
        -128 => 1,
        -127..=-1 => 2,
        0..=127 => 3,
    };
}

fn wide(x: i64) -> i32 {
    return match (x) {
        -9223372036854775808..0 => -1,
        0 => 0,
        1..=9223372036854775807 => 1,
    };
}

fn small(x: u3) -> i32 {
    return match (x) {
        0..=3 => 0,
        4 | 5 => 1,
        6 => 2,
        7 => 3,
    };
}

fn flags(xs: bool[..]) -> str {
    return match (xs) {
        [] => "none",
        [true, ..] => "starts true",
        [false] => "just false",
        [false, .., true] => "ends true",
        [_, .., false] => "ends false",
    };
}

fn fixed(xs: bool[2]) -> i32 {
    return match (xs) {
        [true, _] => 1,
        [_, true] => 2,
        [false, false] => 3,
    };
}

fn main() -> void {
    std::println("{} {} {} {} {} {} {}", nested(shape::DOT(.L)), nested(shape::DOT(.R)), nested(shape::LINE(.L, true)), nested(shape::LINE(.R, false)), nested(shape::LINE(.R, true)), nested(shape::MAYBE(null)), nested(shape::MAYBE(70)));
    std::println("{} {} {} {}", both(.L, .L), both(.R, .R), both(.L, .R), both(.R, .L));
    std::println("{} {} {} {} {}", bytes(0), bytes(127), bytes(128), bytes(254), bytes(255));
    std::println("{} {} {} {}", signed(-128), signed(-1), signed(0), signed(127));
    std::println("{} {} {}", wide(-5), wide(0), wide(9223372036854775807));
    std::println("{} {} {} {}", small(3), small(5), small(6), small(7));
    val bs: bool[] = { false, true, false, true };
    std::println("{}, {}, {}, {}, {}", flags(bs[0..0]), flags(bs[1..]), flags(bs[..1]), flags(bs[..]), flags(bs[..3]));
    std::println("{} {} {}", fixed({ true, false }), fixed({ false, true }), fixed({ false, false }));
}
// expect: 1 2 3 4 5 6 70
// expect: left right across back
// expect: 0 1 2 2 3
// expect: 1 2 3 3
// expect: -1 0 1
// expect: 0 1 2 3
// expect: none, starts true, just false, ends true, ends false
// expect: 1 2 3
