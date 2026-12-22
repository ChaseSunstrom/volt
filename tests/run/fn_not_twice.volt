// fns of one name with the same parameters that calls do tell apart: a method and a fn, static fns
// of two types, and a method and another type's static fn
use std::io;

struct a { x: i32; }
struct b { x: i32; }

attach fn step(static this: a) -> i32 { return 1; }
attach fn step(static this: b) -> i32 { return 2; }

attach fn trade(this: a&, o: a&) -> void {
    val t = this.x;
    this.x = o.x;
    o.x = t;
}
fn trade(p: a&, q: a&) -> void {
    p.trade(q);
}

attach fn size(this: a&) -> i32 { return this.x; }
attach fn size(static this: b, o: a&) -> i32 { return o.x * 2; }

fn main() -> void {
    var p: a = { x: 1 };
    var q: a = { x: 2 };
    trade(&p, &q);
    std::println("{} {} {} {}", a::step(), b::step(), p.x, q.x);
    std::println("{} {}", p.size(), b::size(&p));
}
// expect: 1 2 2 1
// expect: 2 4
