// an error's payload that owns something is deleted where the error becomes a plain `error`, which
// keeps its code only: by try, by return and by a conversion
use std::io;

struct token {
    id: i32;
}
attach fn delete(this: token&) -> void {
    std::println("delete {}", this.id);
}

error E {
    HELD: token,
    PLAIN,
}

fn fails(id: i32) -> E!i32 {
    if (id == 0) {
        return E::PLAIN;
    }
    if (id > 9) {
        return id;
    }
    return E::HELD({ id });
}

fn by_try(id: i32) -> !i32 {
    val n = try fails(id);
    return n + 1;
}

fn by_return(id: i32) -> !i32 {
    return fails(id);
}

fn by_error(id: i32) -> !i32 {
    return E::HELD({ id });
}

fn kept(id: i32) -> E!i32 {
    val n = try fails(id);
    return n + 1;
}

fn main() -> void {
    val ids: i32[] = { 0, 1, 10 };
    for (id) in ids {
        std::println("try {}", by_try(id) catch |e| -1);
        std::println("return {}", by_return(id) catch |e| -1);
    }
    std::println("error {}", by_error(2) catch |e| -1);
    // its own error set carries the payload on, to whoever catches it
    val n = kept(3) catch |e| 0;
    std::println("kept {}", n);
    val e: error = E::HELD({ id: 4 });
    std::println("{}", e);
}
// expect: try -1
// expect: return -1
// expect: delete 1
// expect: try -1
// expect: delete 1
// expect: return -1
// expect: try 11
// expect: return 10
// expect: delete 2
// expect: error -1
// expect: delete 3
// expect: kept 0
// expect: delete 4
// expect: HELD
