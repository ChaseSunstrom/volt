// a move on a way out of the fn (a return, @panic, a call that never returns) isn't a move for the
// code after the loop it's in, nor for the loop's next round: a continue or a round that never runs
// gets there without it
use std::io;

struct token {
    id: i32;
}
attach fn delete(this: token&) -> void {
    std::println("delete {}", this.id);
}

struct both {
    a: token;
    b: i32;
}

error odd {
    ONE,
}

fn eat(t: token) -> void {
}

fn risky(i: i32) -> odd!i32 {
    if (i == 0) {
        return odd::ONE;
    }
    return i;
}

fn never_back() -> never {
    @panic("not here");
}

fn after_catch() -> both {
    var t: token = { id: 1 };
    var i = 0;
    while (i < 3) {
        val k = risky(i) catch |e| {
            i += 1;
            continue;
        };
        return { a: move t, b: k };
    }
    return { a: move t, b: 0 };
}

fn after_continue(n: i32) -> both {
    var t: token = { id: 2 };
    var i = 0;
    while (i < n) {
        if (i == 0) {
            i += 1;
            continue;
        }
        return { a: move t, b: i };
    }
    return { a: move t, b: 0 };
}

fn first_round(n: i32) -> token {
    val t: token = { id: 3 };
    for (i) in 0..n {
        return t;
    }
    return t;
}

fn labelled(n: i32) -> token {
    val t: token = { id: 4 };
    var left = n;
    :out while (left > 0) {
        left -= 1;
        for (i) in 0..n {
            if (i > 0) {
                continue :out;
            }
            if (n > 2) {
                return t;
            }
        }
        @panic("no round got here");
    }
    return t;
}

fn stops(n: i32) -> token {
    val t: token = { id: 5 };
    while (n > 0) {
        if (n > 1) {
            eat(t);
            @panic("n is 0");
        }
        eat(t);
        never_back();
    }
    return t;
}

fn broken(n: i32) -> token {
    var t: token = { id: 6 };
    while (true) {
        if (n > 5) {
            return t;
        }
        if (n > 3) {
            eat(t);
            t = { id: 7 };
            break;
        }
        break;
    }
    return t;
}

fn copies(n: i32) -> token {
    val t: token = { id: 8 };
    comptime for (x) in (1, 2, 3) {
        if (n > x) {
            continue;
        }
        return t;
    }
    return t;
}

fn main() -> void {
    std::println("{} {} {}", after_catch().b, after_continue(5).b, after_continue(1).b);
    std::println("{} {}", first_round(2).id, first_round(0).id);
    std::println("{} {}", labelled(2).id, labelled(3).id);
    std::println("{}", stops(0).id);
    std::println("{} {}", broken(4).id, broken(9).id);
    std::println("{} {}", copies(2).id, copies(9).id);
}
// expect: delete 1
// expect: delete 2
// expect: delete 2
// expect: 1 1 0
// expect: delete 3
// expect: delete 3
// expect: 3 3
// expect: delete 4
// expect: delete 4
// expect: 4 4
// expect: delete 5
// expect: 5
// expect: delete 6
// expect: delete 7
// expect: delete 6
// expect: 7 6
// expect: delete 8
// expect: delete 8
// expect: 8 8
