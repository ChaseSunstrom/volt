// a crate of the everyday kind (tests/interop.rs, inventory): see inv/src/lib.rs
// expect: möbel 0 1
// expect: bad name
// expect: full at 2
// expect: naïve 2.5 7 true
// expect: item 0 bolt 3
// expect: item 1 naïve 5
// expect: true false
// expect: «héllo 😀» hé "q" {}
// expect: true 42
// expect: 2 1 5
// expect: 3 4
use std::io;
use { "inv" } as inv;

fn show(r: inv::InvError!u32) -> void {
    if (r.err) {
        match (&r.err) {
            .BadName => std::println("bad name"),
            .Full(max) => std::println("full at {}", max),
            .NotFound(n) => std::println("no {}", n),
        }
    }
}

fn main() -> !void {
    var v = inv::Inventory::named("mine");
    v.set_title("möbel");
    std::println("{} {} {}", v.title(), try v.add("bolt", 1.5, inv::Place::Shelf), try v.add("naïve", 2.5, inv::Place::Back));
    show(v.add("", 1.0, inv::Place::Shelf));
    show(v.add("nut", 1.0, inv::Place::Shelf));
    var it = try v.get("naïve");
    it.set_type(it.type_() + 6);
    std::println("{} {} {} {}", it.name(), it.price(), it.type_(), it.place() == inv::Place::Back);
    v.map_prices(|| (x: f64) -> f64 { return x * 2.0; });
    val all = v.all();
    for (i) in all.items() {
        std::println("item {} {} {}", i.id(), i.name(), i.price());
    }
    std::println("{} {}", v.delete_(0), v.delete_(0));
    std::println("{} {}", inv::quote("héllo 😀"), inv::MOTTO);
    std::println("{} {}", inv::match_(1, 1), inv::gr_u00f6_u00dfe(21));
    val p = inv::swap_point({ x: 1, y: 2 });
    var q: inv::geo::Point = { x: 3.0, y: 4.0 };
    std::println("{} {} {}", p.x, p.y, inv::geo_len(q));
    q.scale(2.0);
    val m = inv::geo::mid(q, { x: 0.0, y: 0.0 });
    std::println("{} {}", m.x, m.y);
}
