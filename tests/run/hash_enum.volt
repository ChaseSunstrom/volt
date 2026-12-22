// an enum whose variants hold nothing is a key, and hashes in a derived struct, with no derive of its
// own, as it compares with == without one; its hash is the one @derive(hash) gives it
use std::io;

enum color { RED, GREEN, BLUE }

enum level: u8 { LOW = 1, HIGH = 200 }

@attributes([@derive(eq, hash)])
enum derived { RED, GREEN, BLUE }

@attributes([@derive(eq, hash)])
struct pixel {
    c: color;
    alpha: u24;
}

fn main() -> void {
    var m: std::map<color, i32> = {};
    m.put(color::RED, 1);
    m.put(color::BLUE, 3);
    m.put(color::RED, 5);
    std::println("{} {} {}", m.len, *(m.get(color::RED) ?? return), m.contains(color::GREEN));
    var s: std::set<(color, level)> = {};
    std::println("{} {} {}", s.add((color::RED, level::LOW)), s.add((color::RED, level::HIGH)), s.add((color::RED, level::LOW)));
    val a: pixel = { c: color::GREEN, alpha: 0xFFFFFF };
    var b = copy a;
    std::println("{}", a.hash() == b.hash());
    b.c = color::BLUE;
    std::println("{}", a.hash() == b.hash());
    val (x, y) = (color::BLUE, derived::BLUE);
    std::println("{}", x.hash() == y.hash());
}
// expect: 2 5 false
// expect: true true false
// expect: true
// expect: false
// expect: true
