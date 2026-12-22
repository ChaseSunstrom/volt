// a C++ function with C's ... takes what C would after the parameters it names: numbers, C's text, a
// place's or an object's address, a struct C lays out, an enum
use std::io;
use { "cpp_variadic.hpp" } as cpp;

fn text(b: u8[100]&) -> std::string {
    var s: std::string = {};
    for (c) in b {
        if (c == 0) {
            break;
        }
        s.push(c);
    }
    return s;
}

var asked: i32 = 0;
fn next() -> i32 {
    asked += 1;
    return asked;
}

fn main() -> void {
    var buf: u8[100];
    val out = @cast<cstr>(&buf[0]);
    val f: f32 = 1.5;
    val name: cstr = "volt";
    std::println("{}", cpp::say(out, 100, "%d %s %.2f %c %lld", 3, name, f, 'x', @cast<i64>(1) << 40));
    std::println("{}", text(&buf));
    std::println("{}", cpp::say(out, 100, "%s|%s", "a", "bc"));
    std::println("{}", text(&buf));
    std::println("{}", cpp::say(out, 100, "none")); // with nothing after them
    std::println("{} {}", cpp::say(null, 0, "%d", 12345), text(&buf));
    val m: cpp::mark = { a: 3, b: 4 };
    std::println("{} {}", cpp::marks(2, m, m), cpp::marks(0));
    var (x, y) = (0, 0);
    std::println("{} {} {}", cpp::fill(2, &x, &y), x, y);
    var j: cpp::journal = {};
    std::println("{} {}", j.note("%d-%d", 4, 5), j.last());
    std::println("{} {}", j.note(2, "%s", "up"), j.last());
    std::println("{} {}", j.note("plain"), j.last());
    std::println("{}", cpp::journal::first(1, 41));
    std::println("{} {}", cpp::try_strict(3, 1) catch |e| -1, cpp::try_strict(-3, 1) catch |e| -1);
    std::println("{} {}", cpp::journal_set(&j, cpp::DEPTH, 6), cpp::journal_set(&j, cpp::setting::TITLE, "title"));
    std::println("{} {} {}", j.last(), cpp::journal_set(null, cpp::DEPTH, 6), cpp::lengths(2, &j, &j));
    val s: str = "abc";
    std::println("{} {} {}", cpp::either("abcd", next()), cpp::either(s, next()), cpp::either("x", next(), 2.5));
    std::println("{}", asked);
}
