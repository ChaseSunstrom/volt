// a loop may run no round at all, so a new value given inside one doesn't replace what was moved
// before it; and a move on the way to a comptime for's break is a move after it
struct token {
    id: i32;
}
attach fn delete(this: token&) -> void {
}

fn eat(t: token) -> void {
}

fn in_while(n: i32) -> i32 {
    var a: token = { id: 1 };
    eat(a);
    var i = 0;
    while (i < n) {
        a = { id: 2 };
        i += 1;
    }
    return a.id;
}

fn in_for(n: i32) -> i32 {
    var b: token = { id: 1 };
    eat(b);
    for (i) in 0..n {
        b = { id: 2 };
    }
    return b.id;
}

fn in_comptime_for(n: i32) -> i32 {
    val c: token = { id: 1 };
    comptime for (x) in (1, 2) {
        if (x == n) {
            eat(c);
            break;
        }
    }
    return c.id;
}

fn main() -> void {
    in_while(0);
    in_for(0);
    in_comptime_for(1);
}
// error: 'a' was moved earlier
// error: 'b' was moved earlier
// error: 'c' was moved earlier
