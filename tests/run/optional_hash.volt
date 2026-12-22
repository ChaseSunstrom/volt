// an optional's hash is made from its value's, whatever that is: the largest u64 too, where adding one
// to it stopped a debug build
use std::io;

struct all_ones {
    n: i32;
}

attach fn hash(this: all_ones&) -> u64 {
    return 0xFFFFFFFFFFFFFFFF;
}

attach fn eq(this: all_ones&, other: all_ones&) -> bool {
    return this.n == other.n;
}

fn main() -> void {
    val none: all_ones? = null;
    val one: all_ones? = { n: 1 };
    std::println("{} {}", none.hash() == none.hash(), one.hash() == one.hash());
    var m: std::map<all_ones?, str> = {};
    m.put(null, "none");
    m.put({ n: 1 }, "one");
    m.put({ n: 2 }, "two");
    std::println("{} {} {}", *(m.get(null) ?? return), *(m.get({ n: 1 }) ?? return), *(m.get({ n: 2 }) ?? return));
}
// expect: true true
// expect: none one two
