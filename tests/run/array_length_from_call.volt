// a T[] whose length comes from a call that takes an owned local: the call is checked for its type
// first, and that doesn't count as the move
use std::io;

struct token {
    id: i32;
}
attach fn delete(this: token&) -> void {
    std::println("delete {}", this.id);
}

fn ids(t: token) -> i32[3] {
    return { t.id, t.id + 1, t.id + 2 };
}

fn main() -> void {
    val t: token = { id: 4 };
    val xs: i32[] = ids(t);
    std::println("{} {}", xs.len, xs);
}
// expect: delete 4
// expect: 3 { 4, 5, 6 }
