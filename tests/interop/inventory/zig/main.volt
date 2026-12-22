// a Zig library of the everyday kind (tests/interop.rs, inventory): see inventory.zig
// expect: 0 1
// expect: ERROR(BadName)
// expect: ERROR(Full)
// expect: 2 naïve
// expect: item 0 1.5 false
// expect: item 1 2.5 false
// expect: 2 4
// expect: 2 2
// expect: «héllo 😀» hé "q" {}
// expect: true 42
// expect: 2 1 5
// expect: 6 return type
// expect: 150
// expect: ERROR(Mixed)
use std::io;
use { "inventory.zig" } as inv;

fn main() -> !void {
    var v = inv::Inventory::init();
    std::println("{} {}", try v.add("bolt", 1.5), try v.add("naïve", 2.5));
    if (val e = v.add("", 1.0)) { std::println("{}?", e); } else |e| { std::println("{}", e); }
    if (val e = v.add("nut", 1.0)) { std::println("{}?", e); } else |e| { std::println("{}", e); }
    std::println("{} {}", v.len(), try v.nameOf(1));
    val all = v.all();
    for (i) in all.items() {
        std::println("item {} {} {}", i.id, i.price, i.error_);
    }
    val st: inv::Inventory_Stats = v.stats();
    std::println("{} {}", st.count, st.total);
    val w = v.into();
    std::println("{} {}", w.len(), w.finish());
    std::println("{} {}", try inv::quote("héllo 😀"), inv::motto);
    std::println("{} {}", inv::match_(1, 1), inv::gr_u00f6_u00dfe(21));
    val p = inv::swapPoint({ x: 1, y: 2 });
    std::println("{} {} {}", p.x, p.y, inv::len2({ x: 3.0, y: 4.0 }));
    val xs: i32[3] = { 1, 2, 3 };
    var sum = 0;
    inv::each(xs[..], |sum&| (x: i32) -> void { sum += x; });
    std::println("{} {} {}", sum, inv::placeName(inv::Place::return_), inv::placeName(inv::Place::type_));
    val a = inv::money::Money::of(100, inv::Currency::eur);
    std::println("{}", (try a.plus(inv::money::Money::of(50, inv::money::Currency::eur))).cents);
    if (val e = a.plus(inv::money::Money::of(50, inv::Currency::defer_))) { std::println("{}?", e.cents); } else |e| { std::println("{}", e); }
}
