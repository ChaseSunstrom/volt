// compile-time code is ordinary Volt: methods (one that changes its receiver too), optionals narrowed
// by if and while, T[] lengths, .VARIANT arguments, types named by a loop variable
use std::io;

struct pt {
    x: i32;
    y: i32 = 2;
    tag: str? = null;
}

attach fn sum(this: pt&) -> i32 {
    return this.x + this.y;
}

attach fn bump(this: pt&, n: i32) -> void {
    this.x += n;
}

attach fn twice(this: pt) -> pt {
    return { x: this.x * 2, y: this.y * 2 };
}

<T: type, N: usize> struct ring {
    items: T[N];
    at: usize = 0;
}

<T: type, N: usize> attach fn push(this: ring<T, N>&, v: T) -> void {
    this.items[this.at % N] = v;
    this.at += 1;
}

enum op {
    ADD: i32,
    DOUBLE,
}

comptime fn methods() -> i32 {
    var p: pt = { x: 1 };
    p.bump(5);
    val q = p.twice();
    return p.sum() * 100 + q.sum();
}

comptime fn rings() -> i32[3] {
    var r: ring<i32, 3> = { items: {} };
    for (i) in 0..5 {
        r.push(i * 10);
    }
    return r.items;
}

comptime fn next(n: i32) -> i32? {
    if (n > 0) {
        return n - 1;
    }
    return null;
}

comptime fn narrow(x: i32?) -> i32 {
    if (x) {
        return x + 1;
    }
    return -1;
}

comptime fn countdown(from: i32) -> i32 {
    var cur: i32? = from;
    var total = 0;
    while (cur) {
        total += cur;
        cur = next(cur);
        if (cur == null) {
            total += 1000;
        }
    }
    return total + (cur ?? 5);
}

comptime fn bound(x: i32?) -> i32 {
    if (val n = x) {
        return n * 2;
    } else {
        return 0;
    }
}

comptime fn run(ops: op[..], from: i32, last: op) -> i32 {
    var r = from;
    for (o) in ops {
        r = match (o) { .ADD(n) => r + n, .DOUBLE => r * 2 };
    }
    return match (last) { .ADD(n) => r + n, .DOUBLE => r * 2 };
}

comptime fn program() -> i32 {
    val ops: op[] = { op::ADD(3), .DOUBLE, .ADD(1) };
    return run(ops[..], 2, .DOUBLE);
}

comptime fn field_types(T: type) -> str {
    var s = "";
    for (f) in @typeinfo(T).fields {
        s = s + f.name + ":" + @typeinfo(f.field_type).short_name + " ";
    }
    return s;
}

comptime fn widest(T: type) -> usize {
    var most: usize = 0;
    for (f) in @typeinfo(T).fields {
        val U = f.field_type;
        var z: U[2];
        if (@sizeof(U) * z.len > most) {
            most = @sizeof(U) * z.len;
        }
    }
    return most;
}

struct mixed {
    a: i32;
    b: u8[4];
    c: i64?;
}

fn main() -> void {
    std::println("{} {}", methods(), rings());
    std::println("{} {} {} {} {}", narrow(3), narrow(null), countdown(3), bound(21), bound(null));
    std::println("{}", program());
    std::println("{}{}", field_types(mixed), widest(mixed));
    comptime val xs: i32[] = { 1, 2, 3 };
    comptime for (x) in xs {
        std::print("{} ", x);
    }
    std::println("{}", xs.len);
}
// expect: 816 { 30, 40, 20 }
// expect: 4 -1 1011 42 0
// expect: 22
// expect: a:i32 b:u8[4] c:i64? 32
// expect: 1 2 3 3
