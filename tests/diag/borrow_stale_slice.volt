// A slice of a view (v[1..3], xs.items()[1..]) looks into the same container the view does
use std::io;
use std::text;
use std::vec;

struct grid {
    rows: std::vec<i32[4]>;
}

fn main() -> void {
    var s = std::string::from("abcdefghijklmnop");
    val v = s.as_str();
    val part = v[1..3];
    val rest = s.as_str()[2..];
    val same = "a literal"[2..];
    s.append("longer than the room it has");
    std::println("{} {}", part, same);
    std::println("{}", rest);
    var xs: std::vec<i32> = {};
    xs.push(1);
    val some = xs.items()[..1];
    xs.push(2);
    std::println("{}", some);
    var g: grid = { rows: {} };
    g.rows.push({ 1, 2, 3, 4 });
    val row = g.rows[0][1..];
    g.rows.push({ 5, 6, 7, 8 });
    std::println("{}", row);
    // the strs a container holds look elsewhere
    var names: std::vec<str> = {};
    names.push("first");
    val f = names[0][1..];
    names.push("second");
    std::println("{}", f);
}
