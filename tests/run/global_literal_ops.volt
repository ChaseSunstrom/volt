// a global's literal may hold several values worked out with operators, beside other globals
use std::io;

struct mask {
    low: u32;
    high: u32;
    both: (u32, i64);
}

val BIT: u32 = 3;
val TABLE: u32[3] = { 1 << 2, 1 << BIT, BIT };
val MASK: mask = { low: 1 << 4, high: BIT << 5, both: (7 * BIT, 1 << 40) };
var pairs: (u32, u32) = (BIT + 1, BIT - 1);

fn main() -> void {
    pairs.0 += 1;
    std::println("{} {} {}", TABLE, MASK, pairs);
}
// expect: { 4, 8, 3 } mask { low: 16, high: 96, both: (21, 1099511627776) } (5, 2)
