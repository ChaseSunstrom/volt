// inside `if (x)` and `while (x)`, x can be tested, defaulted and given a whole optional again: the
// branch may have changed it
use std::io;

struct token {
    id: i32;
}
attach fn delete(this: token&) -> void {
    std::println("delete {}", this.id);
}

fn next(n: i32) -> i32? {
    if (n > 0) {
        return n - 1;
    }
    return null;
}

struct cell {
    n: i32;
    next: cell* = null;
}

fn main() -> void {
    var cur: i32? = 5;
    while (cur) {
        std::print("{} ", cur);
        cur = next(cur);
        if (cur) {
            cur = next(cur);
        }
        if (cur == null) {
            std::print("last ");
        }
        std::print("{} ", cur ?? -1);
    }
    std::println("");
    if (cur != null) {
        std::println("never");
    }
    cur = 1;
    if (cur) {
        cur = if (cur > 5) 9 else null;
        std::println("{}", cur == null);
        cur = next(3);
        std::println("{}", null != cur);
    }
    var t: token? = { id: 1 };
    if (t) {
        t = { id: 2 };
        std::println("{}", t.id);
        t = null;
        std::println("{}", t == null);
        t = { id: 3 };
    }
    // a bool?'s value is a condition itself
    var b: bool? = false;
    if (b) {
        std::println("{}", if (b) "true" else "false");
    }
    var c: cell = { n: 1 };
    var d: cell = { n: 2, next: &c };
    var p: cell* = &d;
    while (p) {
        std::println("cell {}", p.n);
        p = p.next;
        if (p) {
            std::println("then {}", p.n);
        }
    }
}
// expect: 5 3 3 1 1 last -1 
// expect: true
// expect: true
// expect: delete 1
// expect: 2
// expect: delete 2
// expect: true
// expect: false
// expect: cell 2
// expect: then 1
// expect: cell 1
// expect: delete 3
