// pointers as elements and keys: compared and hashed by address, as == and < do, in every container and
// slice method (many called eq, cmp or hash on the pointer itself, which asks for p->eq() instead)
use std::io;

@attributes([@derive(eq, hash)])
struct edge {
    to: i32*;
    back: i32*;
}

fn main() -> !void {
    var a: i32[4] = { 40, 30, 20, 10 }; // the addresses go up as the values go down
    val none: i32* = null;
    var v: i32*[4] = { &a[2], &a[0], &a[3], &a[1] };
    val s = v[..];
    std::println("{} {}", s.is_sorted(), s.contains(none));
    s.sort();
    std::println("{} {} {}", s.is_sorted(), **s.min(), **s.max());
    std::println("{} {} {}", s.binary_search(v[1]) ?? 9, s.lower_bound(v[3]), s.index_of(v[2]) ?? 9);
    std::println("{}", s.binary_search(none) == null);

    var twice: std::vec<i32*> = {};
    for (p) in s {
        try twice.push(p);
        try twice.push(p);
    }
    twice.dedup();
    std::println("{} {}", twice.len, twice.items().eq(&s));

    var seen: std::map<i32*, str> = {};
    seen.put(&a[0], "first");
    seen.put(&a[1], "second");
    seen.put(&a[0], "again");
    std::println("{} {} {}", seen.len, *(seen.get(&a[0]) ?? return), seen.contains(&a[2]));
    val gone = seen.remove(&a[1]) ?? "";
    std::println("{} {}", gone, seen.len);
    var set: std::set<i32*> = {};
    std::println("{} {} {}", set.add(&a[3]), set.add(&a[3]), set.contains(&a[3]));

    var sorted: std::sorted_map<i32*, i32> = {};
    for (i) in 0..4 {
        sorted.put(&a[3 - i], a[3 - i]);
    }
    for (e) in sorted.iter() {
        std::print("{} ", *e.value);
    }
    std::println("{}", *(sorted.get(&a[2]) ?? return));

    var h: std::heap<i32*> = {};
    for (i) in 0..4 {
        h.push(&a[3 - i]);
    }
    for (i) in 0..4 {
        std::print("{} ", **h.peek());
        h.pop();
    }
    std::println("|");

    val e: edge = { to: &a[0], back: &a[1] };
    var f = copy e;
    std::println("{} {}", e == f, e.hash() == f.hash());
    f.back = &a[2];
    std::println("{} {}", e == f, e.hash() == f.hash());
}
// expect: false false
// expect: true 40 10
// expect: 1 3 2
// expect: true
// expect: 4 true
// expect: 2 again false
// expect: second 1
// expect: true false true
// expect: 40 30 20 10 20
// expect: 40 30 20 10 |
// expect: true true
// expect: false false
