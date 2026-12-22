// methods that end the value they take, each in its own way, and what Zig or Volt can't take: see
// odd.zig
// expect: 12 24 true 12
// expect: 12 12 12 12 12 1
// expect: 9 9 0
// expect: true false 5
// expect: 7 3
use std::io;
use { "odd.zig" } as odd;

fn buf(n: usize) -> odd::Buf {
    return odd::Buf::init(n) catch @panic("out of memory");
}

fn main() -> !void {
    // (lent: still there after each)
    val b = buf(4);
    std::println("{} {} {} {}", b.sum(), b.twice(), b.has(3), b.sum());
    std::print("{} {} {} {} ", buf(4).byHelper(), buf(4).byFile(), buf(4).byAlias(), buf(4).byPointer());
    std::println("{} {}", buf(4).byField(), buf(4).byGrowing());
    std::print("{} ", buf(3).byKeeping());
    std::print("{} ", odd::freeKept());
    std::println("{}", odd::freeKept());
    val at = odd::at(5);
    std::println("{} {} {}", at.level.flip() == odd::Level::low, at.level == odd::Level::low, at.n);
    std::println("{} {}", odd::fine(), odd::pair(5, 2).match_());
}
