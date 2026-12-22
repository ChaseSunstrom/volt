// fns of one name with the same parameters that calls do tell apart: a method and a fn, and static
// fns of two types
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

fn main() -> void {
    var p: a = { x: 1 };
    var q: a = { x: 2 };
    trade(&p, &q);
    std::println("{} {} {} {}", a::step(), b::step(), p.x, q.x);
}
// expect: 1 2 2 1
