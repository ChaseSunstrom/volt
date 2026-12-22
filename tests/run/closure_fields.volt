// a closure kept in a struct field, reached through a reference or written for a std::func parameter is
// called like any fn, and one passed as a fn(T) -> U says what T and U are
use std::io;

struct token {
    id: i32;
}
attach fn delete(this: token&) -> void {
    std::println("delete {}", this.id);
}

<F: type> struct held {
    f: F;
    calls: i32 = 0;
}

<F: type> fn hold(f: F) -> held<F> {
    return { f: f };
}

<F: type> fn twice(f: F&, x: i32) -> i32 {
    return f(f(x));
}

<T: type, U: type> fn mapped(xs: T[..], f: fn(T) -> U) -> std::vec<U> {
    var out: std::vec<U> = {};
    for (x) in xs {
        out.push(f(x));
    }
    return out;
}

fn main() -> void {
    val t: token = { id: 7 };
    val h = hold(|move t| (x: i32) -> i32 { return x * 2 + t.id; });
    val r = &h;
    std::println("{} {} {}", h.f(1), (h.f)(2), r.f(3));
    std::println("{}", twice(&h.f, 1));

    var fs: std::vec<std::func<fn(i32) -> i32>> = {};
    for (i) in 1..3 {
        val e: token = { id: i * 10 };
        fs.push(|move e, i| (n: i32) -> i32 { return n + e.id + i; });
    }
    for (f&) in fs.items() {
        std::println("{}", f(100));
    }

    val ns: i32[] = { 1, 2, 3 };
    val halves = mapped(ns[..], || (x: i32) -> f64 { return x as f64 / 2.0; });
    std::println("{}", halves.items());
}
// expect: 9 11 13
// expect: 25
// expect: 111
// expect: 122
// expect: { 0.5, 1, 1.5 }
// expect: delete 20
// expect: delete 10
// expect: delete 7
