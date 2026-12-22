// a TypeScript module of the everyday kind (tests/interop.rs, inventory): see inventory.ts
// expect: möbel 0 1
// expect: item 0 bolt 3 7 ß false
// expect: item 1 naïve 5 7 ß true
// expect: 8 2 true
// expect: «héllo 😀» hé "q" {} 😀
// expect: 1:2 42 6
// expect: [a][b][ç] 5
use std::io;
use { "inventory.ts" } as inv;

fn main() -> void {
    var v = inv::Inventory::named("möbel");
    std::println("{} {} {}", v.title(), v.add("bolt", 1.5, inv::Place::Shelf), v.add("naïve", 2.5, inv::Place::Back));
    v.mapPrices(|| (x: f64) -> f64 { return x * 2.0; });
    val all = v.all();
    for (i&) in all.items() {
        std::println("item {} {} {} {} {} {}", i.id, i.name, i.price, i.match_, i.fn_, i.place == inv::Place::Back);
    }
    std::println("{} {} {}", v.total(), v.limit(), v.delete_(0.0));
    std::println("{} {}", inv::quote("héllo 😀"), inv::MOTTO);
    std::println("{} {} {}", inv::match_(1.0, 2.0), inv::gr_u00f6_u00dfe(21.0), inv::nul().len());
    for (s) in inv::split("a,b,ç").items() {
        std::print("[{}]", s);
    }
    std::println(" {}", inv::later(4.0));
}
