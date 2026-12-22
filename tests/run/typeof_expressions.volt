// @typeof takes any expression: it's checked for its type and never run, and what it would move
// stays where it is
use std::io;

struct token {
    id: i32;
}
attach fn delete(this: token&) -> void {
    std::println("delete {}", this.id);
}

struct pair {
    a: i32;
    b: f64;
}

fn loud() -> i64 {
    std::println("ran");
    return 3;
}

fn eat(t: token) -> u8 {
    return 1;
}

<T: type>
fn field_types(v: T&) -> void {
    comptime for (f) in @typeinfo(T).fields {
        val twice: @typeof(@field(v, f.name)) = @field(v, f.name) + @field(v, f.name);
        std::println("{} {} {}", f.name, @typeinfo(f.field_type).short_name, twice);
    }
}

fn main() -> void {
    val a = 1;
    val b: i64 = 2;
    val p: pair = { a: 7, b: 0.5 };
    val xs: u8[3] = { 1, 2, 3 };
    val t: token = { id: 1 };
    val sum: @typeof(a + b) = 5;
    val half: @typeof(p.b) = 1;
    val big: @typeof(loud()) = 9;
    val el: @typeof(xs[0]) = 255;
    val n: @typeof(eat(t)) = 4;
    std::println("{} {} {} {} {} {}", sum, half, big, el, n, t.id);
    std::println("{} {} {}", @typeinfo(@typeof(a + b)).short_name, @sizeof(@typeof(p.b)), @typeinfo(@typeof(a < 2)).short_name);
    var list: std::vec<@typeof(&p)> = {};
    list.push(&p);
    std::println("{}", list[0].a);
    field_types(&p);
}
// expect: 5 1 9 255 4 1
// expect: i64 8 bool
// expect: 7
// expect: a i32 14
// expect: b f64 1
// expect: delete 1
