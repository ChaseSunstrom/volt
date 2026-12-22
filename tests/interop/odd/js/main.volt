// modules with members Volt can't take: see odd.ts and bundle.js
// expect: a-b<1>}<2>true
// expect: ab344 High
// expect: 8 rect 40 1 true 3
// expect: 6 2 5
// expect: 9 true 10 7
// expect: 42 3
use std::io;
use { "odd.ts" } as odd;
use { "bundle.js" } as bundle;

fn main() -> void {
    std::println("{}", odd::clean("a{b"));
    std::println("{} {}", odd::texts(), odd::named(odd::Kind::High));
    val r = odd::Rect::new(1.0);
    r.set_width(8.0);
    std::println("{} {} {} {} {} {}", r.width(), r.name(), r.area(), odd::Rect::made(), r.square(), r.match_(5.0, 2.0));
    val p = odd::moved({ x: 1.0, y: 5.0 });
    std::println("{} {} {}", odd::match_::new().type_(), p.x, p.y);
    std::println("{} {} {} {}", odd::same(9.0), odd::odd(3.0), odd::listed(9.0), odd::Shown::new().self().n());
    val c = bundle::Counter::new();
    c.set_n(1.0);
    std::println("{} {}", bundle::twice(21.0), c.add(2.0));
}
