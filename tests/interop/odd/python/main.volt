// a module with members Volt can't take: see odd.py
// expect: func	odd	fn1e-07 -9223372036854775808
// expect: true true
// expect: true true A
// expect: 1234 5 6
// expect: 5 false
// expect: 7 b true
// expect: 1.5 8
use std::io;
use std::string;
use { "odd.py" } as odd;

fn main() -> void {
    val m = odd::match_::new();
    std::println("{} {}", odd::TINY, odd::LAST);
    std::println("{} {}", odd::wide(odd::Wide::TOP) == odd::Wide::TOP, @cast<u64>(odd::Wide::TOP) == 18446744073709551615);
    std::println("{} {} {}", odd::wider(odd::Wider::TOP) == odd::Wider::TOP, odd::wider(odd::Wider::LOW) == odd::Wider::LOW, odd::word(odd::Word::match_));
    var items: i64[1] = { 3 };
    std::println("{} {} {}", m.go(1, 2, items[..], 4), m.type_(), m.new());
    std::println("{} {}", odd::gr_u00f6_u00dfe::made().type_(), odd::gr_u00f6_u00dfe::new().is_null());
    val p = odd::Pair::new(7, "b");
    std::println("{} {} {}", p.a(), p.b(), odd::odd(3));
    std::println("{} {}", odd::defaults(1, 2, 0.5, 4), odd::noted(8));
}
