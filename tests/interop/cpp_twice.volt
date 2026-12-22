// C++ functions of one name that only look like the same one written twice
use std::io;
use cpp { "twice.hpp" } as c;

fn main() -> void {
    var a: c::slot = { n: 1 };
    var b: c::slot = { n: 2 };
    a.swap(&b);
    std::println("{} {}", a.n, b.n);
    c::swap(&a, &b);
    std::println("{} {}", a.n, b.n);
    std::println("{} {} {} {}", c::fast::step(), c::slow::step(), c::fast::steady(), c::slow::steady());
    var g: c::gauge = { v: 0 };
    g.bump();
    g.bump(1, 2.5);
    std::println("{}", g.v);
}
