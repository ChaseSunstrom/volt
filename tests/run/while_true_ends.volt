// while (true) goes on until a break, so a fn that returns from inside one needs no return after it,
// and what it moves on the way out isn't moved for the next pass
use std::io;

struct token {
    id: i32;
}
attach fn delete(this: token&) -> void {
    std::println("delete {}", this.id);
}

fn first_over(n: i32) -> i32 {
    var i = 1;
    while (true) {
        i *= 2;
        if (i > n) {
            return i;
        }
    }
}

fn found(want: i32) -> token {
    var i = 0;
    while (true) {
        val t: token = { id: i };
        if (i == want) {
            return t;
        }
        i += 1;
    }
}

fn nested(n: i32) -> str {
    while (true) {
        while (true) {
            if (n > 0) {
                break;
            }
            return "inner";
        }
        return "outer";
    }
}

fn leaves(n: i32) -> i32 {
    while (true) {
        if (n > 0) {
            break;
        }
        return 0;
    }
    return n;
}

fn main() -> void {
    std::println("{} {} {} {} {}", first_over(9), nested(0), nested(1), leaves(0), leaves(5));
    std::println("{}", found(1).id);
}
// expect: 16 inner outer 0 5
// expect: delete 0
// expect: delete 1
// expect: 1
