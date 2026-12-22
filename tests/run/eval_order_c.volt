// (eval_order.volt with the C backend) operands, arguments and literal entries are evaluated left to right on both backends: a variable read
// before a call that changes it gives its value of before the call
use std::io;

struct pair {
    a: i32;
    b: i32;
}

fn bump(p: i32&) -> i32 {
    *p += 1;
    return *p;
}

fn join(a: i32, b: i32) -> i32 {
    return a * 100 + b;
}

attach fn sum(this: pair, n: i32) -> i32 {
    return (this.a + this.b) * 10 + n;
}

fn change(p: pair&) -> i32 {
    p.a = 9;
    return 1;
}

fn main() -> void {
    var x = 1;
    std::println("{} {}", join(x, bump(&x)), x);
    std::println("{} {}", x == bump(&x), x < bump(&x));
    std::println("{}", x * 100 + bump(&x));
    std::println("{}", (x, bump(&x), x));
    val xs: i32[3] = { x, bump(&x), x };
    std::println("{}", xs);
    val p: pair = { a: x, b: bump(&x) };
    std::println("{} {}", p.a, p.b);
    var q: pair = { a: 1, b: 2 };
    std::println("{}", q.sum(change(&q)));
    // a closure's captures change by its own call only
    var add = |x&| (k: i32) -> i32 {
        x += k;
        return x;
    };
    std::println("{}", join(x, add(3)));
    std::println("{}", join(add(1), add(1)));
}
// expect: 102 2
// expect: false true
// expect: 405
// expect: (5, 6, 6)
// expect: { 6, 7, 7 }
// expect: 7 8
// expect: 31
// expect: 811
// expect: 1213
// flags: --backend c
