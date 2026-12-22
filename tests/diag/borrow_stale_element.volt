// A reference to an element of a container (&xs[0]), or to a field of one, looks into the container
// as one that at() gives does: a push after it may leave it looking at what's gone
use std::io;
use std::vec;

struct point {
    x: i32;
    near: i32&;
}

struct shapes {
    all: std::vec<point>;
}

fn first(s: shapes&, n: i32&) -> i32 {
    val p = &s.all[0];
    s.all.push({ x: 2, near: n });
    return p.x;
}

fn main() -> void {
    val n = 7;
    var xs: std::vec<point> = {};
    xs.push({ x: 1, near: &n });
    val p = &xs[0];
    val x = &xs[0].x;
    val y = &p.x;
    val near = &*xs[0].near; // what it refers to isn't the container's
    val copied = xs[0].x;
    xs.push({ x: 2, near: &n });
    std::println("{} {}", near, copied);
    std::println("{}", p.x);
    std::println("{}", x);
    std::println("{}", y);
    val again = &xs[0];
    std::println("{}", again.x);
    var s: shapes = { all: move xs };
    std::println("{}", first(&s, &n));
}
