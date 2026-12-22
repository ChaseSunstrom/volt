// match on an optional: null matches none, `_` and a name the whole optional, and any other pattern
// the value in it (a literal, a range, a variant, a tuple, a slice), at run and at compile time
use std::io;

enum shape {
    CIRCLE: f64,
    RECT: (f64, f64),
    POINT,
}

fn digit(x: i32?) -> str {
    return match (x) {
        1 => "one",
        2 | 3 => "two or three",
        null => "none",
        4..=9 => "more",
        n if (n ?? 0) < 0 => "negative",
        default => "big",
    };
}

// every value covered without a default: null, and each variant
fn area(s: shape?) -> f64 {
    match (s) {
        .CIRCLE(r) => { return 3.0 * r * r; },
        .RECT(w, h) => { return w * h; },
        POINT => { return 0.0; },
        null => { return -1.0; },
    }
}

fn flag(b: bool?) -> i32 {
    return match (b) {
        true => 1,
        false => 0,
        null => -1,
    };
}

fn word(s: str?) -> i32 {
    return match (s) {
        "yes" => 1,
        null => 2,
        default => 3,
    };
}

// an optional in an optional, a tuple and a slice in one
fn deep(x: i32??) -> str {
    return match (x) {
        7 => "seven",
        null => "none",
        default => "other",
    };
}

fn pair(p: (i32?, bool)?) -> i32 {
    return match (p) {
        (1, true) => 1,
        (null, _) => 2,
        (_, false) => 3,
        null => 4,
        default => 5,
    };
}

fn first(xs: i32[..]?) -> i32 {
    return match (xs) {
        [] => 0,
        [x, ..] => x,
        null => -1,
    };
}

// the value in place, through x&
fn grow(s: shape?&) -> void {
    match (s) {
        .CIRCLE(r&) => { *r *= 2.0; },
        default => {},
    }
}

// an owned payload is only looked at, and a temporary's is deleted
fn name(n: i32) -> std::string? {
    if (n == 0) {
        return null;
    }
    return std::fmt::format("n{}", n);
}

comptime fn small(x: i32?) -> str {
    match (x) {
        1 | 2 => { return "small"; },
        null => { return "none"; },
        default => { return "large"; },
    }
}

fn main() -> void {
    std::println("{} {} {} {} {} {}", digit(1), digit(3), digit(null), digit(7), digit(-4), digit(40));
    std::println("{} {} {} {}", area(shape::CIRCLE(1.0)), area(shape::RECT(2.0, 3.0)), area(shape::POINT), area(null));
    std::println("{} {} {}", flag(true), flag(false), flag(null));
    std::println("{} {} {}", word("yes"), word(null), word("no"));
    val inner: i32? = null;
    std::println("{} {} {}", deep(7), deep(null), deep(inner));
    std::println("{} {} {} {} {}", pair((1, true)), pair((null, true)), pair((8, false)), pair(null), pair((8, true)));
    val xs: i32[3] = { 5, 6, 7 };
    std::println("{} {} {}", first(xs[..]), first(xs[0..0]), first(null));
    var s: shape? = shape::CIRCLE(1.0);
    grow(&s);
    std::println("{}", area(s));
    match (name(3)) {
        null => std::println("no name"),
        default => std::println("a name"),
    }
    std::println("{} {} {}", small(2), small(null), small(9));
    comptime val c: i32? = 2;
    comptime match (c) {
        null => std::println("null"),
        2 => std::println("two"),
        default => std::println("other"),
    }
}
// expect: one two or three none more negative big
// expect: 3 6 0 -1
// expect: 1 0 -1
// expect: 1 2 3
// expect: seven none other
// expect: 1 2 3 4 5
// expect: 5 0 -1
// expect: 12
// expect: a name
// expect: small none large
// expect: two
