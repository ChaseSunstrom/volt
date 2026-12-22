// flags: --release
// reserve with a count no memory could hold says OUT_OF_MEMORY and leaves the container as it was: the
// size in bytes (or a map's slots) isn't counted past the end of a usize, which stopped a debug build
// with an overflow and left map.reserve looping forever in a release one
use std::io;

fn main() -> void {
    val most = usize::max_value();
    var bytes: std::vec<u8> = {};
    bytes.reserve(most) catch |e| std::println("vec<u8> {}", e);
    var words: std::vec<u64> = {};
    words.reserve(most / 8) catch |e| std::println("vec<u64> {}", e);
    var q: std::deque<u8> = {};
    q.push_back(7);
    q.reserve(most) catch |e| std::println("deque {}", e);
    var s = std::string::from("text");
    s.reserve(most) catch |e| std::println("string {}", e);
    var m: std::map<u32, u32> = {};
    m.put(1, 2);
    val counts: usize[] = { most, most / 2, most / 4 + 1, most / 8 };
    for (n) in counts {
        m.reserve(n) catch |e| std::println("map {}", e);
    }
    std::println("{} {} {}", *q.at(0), s, *(m.get(1) ?? return));
}
// expect: vec<u8> OUT_OF_MEMORY
// expect: vec<u64> OUT_OF_MEMORY
// expect: deque OUT_OF_MEMORY
// expect: string OUT_OF_MEMORY
// expect: map OUT_OF_MEMORY
// expect: map OUT_OF_MEMORY
// expect: map OUT_OF_MEMORY
// expect: map OUT_OF_MEMORY
// expect: 7 text 2
