// a program's own types and constants may have the names std uses for its generic parameters: an
// unbound parameter there isn't the program's B, T or N
use std::io;

struct B {
    n: i32;
}
struct T {
    b: B;
}
enum A {
    ONE,
    TWO: B,
}
val N: usize = 3;

<T: type, N: usize> struct ring {
    items: T[N];
    at: usize = 0;
}

<T: type, N: usize> attach fn push(this: ring<T, N>&, v: T) -> void {
    this.items[this.at % N] = v;
    this.at += 1;
}

fn main() -> void {
    var v: std::vec<B> = {};
    v.push({ n: 1 });
    v.push({ n: 2 });
    var m: std::map<i32, T> = {};
    m.put(7, { b: v[1] });
    var r: ring<T, 2> = { items: {} };
    r.push({ b: { n: 5 } });
    r.push({ b: { n: 6 } });
    r.push({ b: { n: 7 } });
    var s: std::vec<A> = {};
    s.push(A::TWO(v[0]));
    val got = m.get(7);
    if (got) {
        std::println("{} {}", got->b.n, N);
    }
    std::println("{} {} {}", r.items[0].b.n, r.items[1].b.n, s.len);
}
// expect: 2 3
// expect: 7 6 1
