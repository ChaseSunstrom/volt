// a struct or enum that holds itself by value has no size: said at the field that closes the circle,
// whichever use comes first. Behind a pointer, a reference or a box it's fine
use std::mem;

struct direct {
    next: direct;
}

struct maybe {
    next: maybe?;
}

struct left {
    r: right[2];
}

struct right {
    l: (i32, left);
}

struct through {
    e: arm;
}

enum arm {
    A: through,
    B,
}

enum tree {
    LEAF: i32,
    NODE: (tree, tree),
}

<T: type> struct growing {
    next: growing<T*>?;
}

<T: type> enum growing_too {
    MORE: (i32, growing_too<T*>?),
    END,
}

struct fine {
    next: std::box<fine>?;
    all: std::vec<fine>;
    up: fine*;
}

fn a(x: maybe) -> void {
}

fn b(x: left) -> void {
}

fn c() -> void {
    val x: through = { e: arm::B };
}

fn d() -> void {
    val t = tree::LEAF(1);
}

fn e(x: growing<i32>*) -> void {
    val n = x->next;
}

fn f(x: direct) -> void {
}

fn f2(x: growing_too<i32>) -> void {
}

fn g() -> void {
    val x: fine = { next: null, all: {}, up: null };
}

fn main() -> void {
    c();
    d();
    g();
}
