// what Volt asks clang of C++'s own classes: made from nothing, called, looped over. With the
// precompiled headers lost at any of those parses the answers are the same (cpp_cache_emptied)
use std::io;
use cpp { "map" } as cs;

fn main() -> void {
    var m: cs::stdcxx::map<i32, f64> = {};
    m.insert_or_assign(1, 2.5);
    for (kv) in m {
        std::println("{} {}", kv.0, kv.1);
    }
    std::println("{} {}", m.size(), *m.at(1));
}
