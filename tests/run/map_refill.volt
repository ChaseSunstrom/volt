// a map filled from another map's iter (a copy, a merge, half of it) takes a few looks a key, as one
// filled in any other order does: iter gave the keys in the order of their slots, which crowds them all
// into one stretch of a map with fewer slots, and every put there walked the whole stretch
use std::io;

var looks: u64 = 0; // keys compared

// every key has one tag, so each full slot a probe passes is a comparison
struct id {
    n: u64;
}

attach fn hash(this: id&) -> u64 {
    return std::map_mix(this.n) >> 7;
}

attach fn eq(this: id&, other: id&) -> bool {
    looks += 1;
    return this.n == other.n;
}

fn few(what: str, puts: usize) -> void {
    std::println("{}: {}", what, looks < @cast<u64>(puts) * 12);
    looks = 0;
}

fn main() -> void {
    val n: usize = 20000;
    var a: std::map<id, usize> = {};
    for (i) in 0..n {
        a.put({ n: @cast<u64>(i) }, i);
    }
    few("filled", n);

    val b = copy a;
    few("copied", n);

    var c: std::map<id, usize> = {};
    for (e) in a.iter() {
        c.put(copy *e.key, *e.value);
    }
    few("from iter", n);

    var d: std::map<id, usize> = {};
    for (i) in 0..n / 2 {
        d.put({ n: @cast<u64>(i + n) }, i + n);
    }
    for (e) in a.iter() {
        d.put(copy *e.key, *e.value);
    }
    few("merged", n * 3 / 2);

    // iter still gives every entry once
    var sum: usize = 0;
    var seen: usize = 0;
    for (e) in d.iter() {
        sum += *e.value;
        seen += 1;
    }
    std::println("{} {} {} {}", b.len, c.len, seen, sum == (n * 3 / 2) * (n * 3 / 2 - 1) / 2);
}
// expect: filled: true
// expect: copied: true
// expect: from iter: true
// expect: merged: true
// expect: 20000 20000 30000 true
