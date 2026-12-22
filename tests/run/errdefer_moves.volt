// errdefer may use what a successful return moves out: returning a value runs no errdefer, so there's
// nothing for it to use after the move. An error, or a call that may give one, still runs them
use std::io;

struct token {
    id: i32;
}
attach fn delete(this: token&) -> void {
    std::println("delete {}", this.id);
}

error E {
    BAD,
}

fn open(id: i32) -> E!token {
    if (id < 0) {
        return E::BAD;
    }
    return { id };
}

fn both(a: i32, b: i32) -> E!(token, token) {
    val x = try open(a);
    errdefer std::println("closing {}", x.id);
    defer std::println("both ends");
    val y = try open(b);
    return (x, y);
}

fn check(a: i32) -> E!i32 {
    if (a > 5) {
        return E::BAD;
    }
    return a;
}

fn late(a: i32) -> E!i32 {
    errdefer std::println("late failed");
    if (a == 0) {
        return E::BAD;
    }
    return check(a);
}

fn main() -> void {
    val p = both(1, 2) catch return;
    std::println("{} {}", p.0.id, p.1.id);
    val q = both(3, -1) catch |e| {
        std::println("{}", e);
        std::println("{} {} {}", late(0) catch -1, late(6) catch -2, late(4) catch -3);
        return;
    };
}
// expect: both ends
// expect: 1 2
// expect: both ends
// expect: closing 3
// expect: delete 3
// expect: BAD
// expect: late failed
// expect: late failed
// expect: -1 -2 4
// expect: delete 2
// expect: delete 1
