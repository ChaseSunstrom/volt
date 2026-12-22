// (eval_order_refs.volt with the C backend) operands, arguments and literal entries are evaluated
// left to right on both backends: a variable read before a call that changes it gives its value of
// before the call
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

fn both(a: i32, t: (i32, i32)) -> i32 {
    return a * 100 + t.0 * 10 + t.1;
}

fn sign(a: i32, up: bool) -> i32 {
    return if (up) a else -a;
}

fn from(ys: i32[3]&, x: i32&) -> i32* {
    *x = 1;
    return &ys[0];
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
    // and one read after the call gives its value of after it
    std::println("{} {}", join(bump(&x), x), bump(&x) + x);
    std::println("{} {}", x + bump(&x) + x, bump(&x) == x);
    // op= reads its place before it runs the value
    x = 1;
    x += bump(&x);
    var f = 1.5;
    val twice = |f&| () -> f64 {
        f *= 2.0;
        return f;
    };
    f += twice();
    var at: usize = 0;
    var ys: i32[3] = { 10, 20, 30 };
    val next = |at&, ys&| () -> i32 {
        at += 1;
        ys[0] = 100;
        return ys[at];
    };
    ys[at] -= next();
    std::println("{} {} {}", x, f, ys);
    x = 0;
    std::println("{}", *(bump(&x) + from(&ys, &x)));
    // a tuple or a comparison of two calls runs them where it's written
    x = 1;
    std::println("{}", both(x, (bump(&x), bump(&x))));
    std::println("{} {}", sign(x, bump(&x) == bump(&x)), x);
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
// expect: 1414 30
// expect: 47 true
// expect: 3 4.5 { -10, 20, 30 }
// expect: 20
// expect: 123
// expect: -3 5
// flags: --backend c
