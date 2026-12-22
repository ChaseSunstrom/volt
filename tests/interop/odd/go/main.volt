// two modules with a sibling of theirs in common, and a package with members Volt can't take: see
// odd/odd.go
// expect: left side, right side
// expect: 3 8 hi volt 42
// expect: true true
// expect: PANIC(send on closed channel)
// expect: PANIC(runtime error: index out of range [5] with length 2)
// expect: PANIC(assignment to entry in nil map)
// expect: PANIC(runtime error: invalid memory address or nil pointer dereference)
// expect: PANIC(runtime error: invalid memory address or nil pointer dereference)
// expect: 2 4
// expect: true 3
use std::io;
use std::string;
use go { "left" } as left;
use go { "right" } as right;
use go { "odd" } as odd;

struct person {}

attach odd::Named -> person {
    fn Name(this) -> std::string {
        return std::string::from("volt");
    }
}

fn answer() -> isize {
    return 42;
}

fn answerer(f: fn(isize) -> isize) -> fn() -> isize {
    return answer;
}

fn main() -> !void {
    std::println("{}, {}", left::Side(), right::Side());
    var tool = odd::NewTool();
    val two: isize[2] = { 7, 7 };
    val p: person = {};
    std::print("{} {} ", tool.Count(two[..]), tool.Use(|| (x: isize) -> isize { return x + 5; }));
    std::println("{} {}", odd::Greet(p), odd::Make(answerer));
    std::println("{} {}", odd::Max == 0xffffffffffffffff, odd::Level::High != odd::Level::Low);
    // each has a try_ form: Go's panic, as an error
    var c = odd::Chan();
    c.close();
    c.try_send(1) catch |e| {
        std::println("{}", e);
    };
    var g = odd::Grid();
    if (g.try_get(5).err) {
        std::println("{}", g.try_get(5).err);
    }
    var m = odd::NilMap();
    m.try_put("a", 1) catch |e| {
        std::println("{}", e);
    };
    var n = odd::Nowhere();
    if (n.try_get().err) {
        std::println("{}", n.try_get().err);
    }
    var node = odd::NewNode();
    if (node.try_After().err) {
        std::println("{}", node.try_After().err);
    }
    std::println("{} {}", g.try_len() catch 0, node.try_Val() catch 0);
    std::println("{} {}", odd::Paint(odd::Color::Red) == odd::Color::Green, odd::Minus(5, 2));
}
