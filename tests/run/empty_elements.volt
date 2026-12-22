// flags: --release
// values of a type that holds nothing (0 bytes) in the collections and in a box: a release build asked
// C to realloc their block to 0 bytes, which frees it and gives null, and the vec then freed it again
use std::io;

struct nothing {}

fn main() -> !void {
    var v: std::vec<nothing> = {};
    for (i) in 0..10 {
        try v.push({});
    }
    try v.extend(v.items());
    val c = copy v;
    var q: std::deque<nothing> = {};
    for (i) in 0..20 {
        q.push_back({});
    }
    var m: std::map<i32, nothing> = {};
    m.put(1, {});
    m.put(2, {});
    val b = try nothing::new({});
    std::println("{} {} {} {}", v.len, c.len, q.len, m.len);

    // a block resized to nothing and back
    val a: std::mem::default_allocator = {};
    var p: i32* = try a.malloc<i32>(100);
    p = try a.realloc<i32>(p, 100, 0);
    p = try a.realloc<i32>(p, 0, 0);
    p = try a.realloc<i32>(p, 0, 4);
    p[3] = 5;
    std::println(p[3]);
    a.free<i32>(p, 4);
}
// expect: 20 20 20 2
// expect: 5
