use std::io;
// operands, arguments and fields are evaluated left to right, also where only one of them has effects
// and the others read what it changes: C leaves the order to its compiler
struct counter { n: i32; }
attach fn next(this: counter&) -> i32 {
    this.n += 1;
    return this.n;
}
struct holder { c: counter; all: i32[3]; }
attach fn both(this: holder&) -> i32 { return show(this.c.n, this.c.next()); }
attach fn after(this: holder&) -> i32 { return show(this.c.next(), this.c.n); }
attach fn slot(this: holder&) -> i32 { return show(this.all[1], this.fill(9)); }
attach fn fill(this: holder&, x: i32) -> i32 {
    this.all[1] = x;
    return 1;
}
struct two { a: i32; b: i32; }
enum shape { DOT, BOX: (i32, i32) }

var g: i32 = 4;
fn bump() -> i32 {
    g += 1;
    return 0;
}
fn tick() -> i32 {
    g += 1;
    return g;
}
fn set(p: i32&) -> i32 {
    *p = 9;
    return 1;
}
fn show(x: i32, y: i32) -> i32 { return x * 100 + y; }
fn sum(t: two, y: i32) -> i32 { return (t.a * 100 + t.b) * 100 + y; }
fn first(t: two, y: i32) -> i32 { return t.a * 100 + y; }
fn clear(t: two&) -> i32 {
    *t = { a: 0, b: 0 };
    return 5;
}

// a struct with an operator of its own: by value (n is read before bump changes it), and one that
// changes its left side, which has to be the struct itself
struct num { v: i32; }
attach operator +(this: num, o: num) -> num { return { v: this.v * 100 + o.v }; }
fn grow(n: num&) -> num {
    n.v += 1;
    return { v: 7 };
}
struct log { n: i32; }
attach operator <<(this: log&, x: i32) -> log& {
    this.n = this.n * 10 + x;
    return this;
}

fn main() -> void {
    // a global, through arithmetic and casts
    std::println("global {}", show(g, bump()));
    std::println("wrapped {}", show(g *% 3, bump()));
    std::println("narrowed {}", show(@cast<i32>(@cast<i3>(g)), bump()));
    std::println("operand {}", g * 100 + tick());
    std::println("compared {}", g == tick());
    // fields through a local, a reference, an array in one
    var c: counter = { n: 1 };
    std::println("field {}", show(c.n, c.next()));
    std::println("then {}", show(c.next(), c.n));
    var h: holder = { c: { n: 1 }, all: { 1, 2, 3 } };
    std::println("both {}", h.both());
    std::println("after {}", h.after());
    std::println("slot {}", h.slot());
    // a local a pointer changes, a whole struct
    var x: i32 = 2;
    std::println("local {}", show(x, set(&x)));
    var t: two = { a: 3, b: 4 };
    std::println("struct {}", first(t, clear(&t)));
    // a closure's variable, a slice's element
    var a: i32[3] = { 1, 2, 3 };
    val s = a[0..3];
    val f = |s| () -> i32 {
        s[1] = 7;
        return 5;
    };
    std::println("slice {}", show(s[1], f()));
    // literals
    val p: two = { a: g, b: tick() };
    std::println("fields {} {}", p.b - p.a, p.b == g);
    val r: i32[2] = { g, tick() };
    std::println("array {}", r[1] - r[0]);
    val u = (g, tick());
    std::println("tuple {}", u.1 - u.0);
    val b = shape::BOX(g, tick());
    match (b) {
        .BOX(w, z) => { std::println("payload {}", z - w); },
        .DOT => {},
    }
    // a value made of two calls, beside a third
    g = 0;
    std::println("made {}", show(tick() *% tick(), tick()));
    std::println("made of a struct {}", sum({ a: tick(), b: tick() }, tick()));
    std::println("made of a compare {}", show(if (tick() < tick()) 1 else 0, tick()));
    // place += value reads the place first
    g = 1;
    g += tick();
    std::println("compound {}", g);
    c.n = 1;
    c.n *= c.next();
    std::println("compound field {}", c.n);
    // operators
    var n: num = { v: 3 };
    std::println("own operator {}", (n + grow(&n)).v);
    var out: log = { n: 0 };
    out << tick() << tick();
    std::println("changed {}", out.n);
}
// expect: global 400
// expect: wrapped 1500
// expect: narrowed -200
// expect: operand 708
// expect: compared false
// expect: field 102
// expect: then 303
// expect: both 102
// expect: after 303
// expect: slot 201
// expect: local 201
// expect: struct 305
// expect: slice 205
// expect: fields 1 true
// expect: array 1
// expect: tuple 1
// expect: payload 1
// expect: made 203
// expect: made of a struct 40506
// expect: made of a compare 109
// expect: compound 3
// expect: compound field 2
// expect: own operator 307
// expect: changed 45
