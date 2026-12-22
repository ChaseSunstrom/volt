// a local read through a reference to it after it moved warns, where naming it would be an error; a
// new value, another target and a view of what the value holds don't
use std::io;

struct named {
    name: std::string = {};
    n: i32 = 0;
}

fn eat(s: std::string) -> void {}

fn field() -> usize {
    var t: named = { name: std::string::from("a"), n: 1 };
    val p = &t.name;
    val u = move t;
    return p.len() + u.name.len();
}

fn some_path(c: bool) -> usize {
    val s = std::string::from("some");
    val r: std::string* = &s;
    if (c) {
        eat(move s);
    }
    return r->len();
}

fn quiet(c: bool) -> usize {
    var a = std::string::from("a");
    val ra = &a;
    eat(move a);
    a = std::string::from("b");
    var n = ra.len();
    val b = std::string::from("b");
    val vb = b.as_str();
    val kept = move b;
    n += vb.len + kept.len();
    val d = std::string::from("d");
    var rd = &d;
    if (c) {
        rd = &a;
    } else {
        eat(move d);
        return n;
    }
    n += rd.len();
    // (in the box, which only changes hands)
    val bx = named::new({ n: 2 }) catch @panic("out of memory");
    val at = &bx.n;
    val held = move bx;
    return n + @cast<usize>(*at + held.n);
}

fn main() -> void {
    val s = std::string::from("hello");
    val r = &s;
    eat(move s);
    std::println("{}", r.len());
    std::println("{} {} {}", field(), some_path(false), quiet(true));
}
