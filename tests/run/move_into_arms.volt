// an owned local that a match arm, a catch fallback, or an `as` to a trait or an optional gives as its value
// moves there: it's deleted once, by whoever has it, and only the arm that ran moved it
use std::io;

struct token {
    id: i32;
}
attach fn delete(this: token&) -> void {
    std::println("delete {}", this.id);
}

trait named {
    fn name(this) -> i32;
}
attach named -> token {
    fn name(this) -> i32 {
        return this.id;
    }
}

error E {
    BAD,
}

fn make(id: i32) -> token {
    return { id };
}

fn maybe(id: i32) -> E!token {
    if (id < 0) {
        return E::BAD;
    }
    return make(id);
}

fn pick(n: i32) -> token {
    val a = make(1);
    val b = make(2);
    return match (n) {
        1 => a,
        2 => b,
        default => make(n),
    };
}

fn or(id: i32, other: token) -> token {
    return maybe(id) catch other;
}

fn main() -> void {
    for (n) in 1..4 {
        val t = pick(n);
        std::println("picked {}", t.id);
    }
    {
        val x = or(-1, make(10));
        val y = or(11, make(12));
        std::println("or {} {}", x.id, y.id);
    }
    {
        val a = make(20);
        val n = a as named;
        std::println("named {}", n.name());
    }
    {
        val a = make(40);
        val o = a as token?;
        std::println("optional {}", o.none);
    }
}
// expect: delete 2
// expect: picked 1
// expect: delete 1
// expect: delete 1
// expect: picked 2
// expect: delete 2
// expect: delete 2
// expect: delete 1
// expect: picked 3
// expect: delete 3
// expect: delete 12
// expect: or 10 11
// expect: delete 11
// expect: delete 10
// expect: named 20
// expect: delete 20
// expect: optional false
// expect: delete 40
