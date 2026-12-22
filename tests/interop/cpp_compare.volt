// C++20 classes compared, and the friends C++ finds only by their arguments
use std::io;
use cpp { "compare.hpp" } as c;

fn main() -> void {
    val a: c::cmp::point = { x: 1, y: 2 };
    val b: c::cmp::point = { x: 1, y: 3 };
    std::println("{} {} {} {} {}", a.op_lt(&b), a.op_le(&a), a.op_gt(&b), a.op_ge(&b), a.op_eq(&b));
    val t: c::cmp::temp = { deg: 21.5 };
    std::println("{} {}", t.op_lt(30.0), t.op_eq(21.5));
    val m: c::cmp::money = { cents: 5 };
    val n: c::cmp::money = { cents: 7 };
    std::println("{} {}", c::cmp::op_lt(&m, &n), c::cmp::op_ge(&m, &n));
    val v = c::cmp::version::new("volt", 1);
    val w = c::cmp::op_add(&v, 2);
    std::println("{} {} {}", c::cmp::op_eq(&v, &w), c::cmp::op_lt(&v, &w), c::cmp::to_text(&w));
    val p: c::cmp::cell<i32> = { v: 1 };
    val q: c::cmp::cell<i32> = { v: 2 };
    std::println("{} {}", p.op_lt(&q), p.op_eq(&q));
}
