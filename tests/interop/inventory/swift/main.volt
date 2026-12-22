// a Swift library of the everyday kind (tests/interop.rs, inventory): see inventory.swift
// expect: möbel 0 1
// expect: ERROR(badName)
// expect: ERROR(full(max: 2))
// expect: 1 naïve 2.5 7
// expect: true 4 true
// expect: «héllo 😀» hé "q" {}
// expect: 1:2 42 6
// expect: 2 1 3
use std::io;
use { "inventory.swift" } as inv;

fn main() -> !void {
    var v = inv::Inventory::new("möbel");
    std::println("{} {} {}", v.title(), try v.add("bolt", 1.5, inv::Place::shelf), try v.add("naïve", 2.5, inv::Place::back));
    if (val e = v.add("", 1.0, inv::Place::shelf)) { std::println("{}?", e); } else |e| { std::println("{}", e); }
    if (val e = v.add("nut", 1.0, inv::Place::shelf)) { std::println("{}?", e); } else |e| { std::println("{}", e); }
    val it = v.find("naïve") ?? @panic("no item");
    std::println("{} {} {} {}", it.id(), it.name(), it.price(), it.func());
    std::println("{} {} {}", v.find("zip") == null, v.total(), v.delete_(0));
    std::println("{} {}", inv::quote("héllo 😀"), inv::motto);
    std::println("{} {} {}", inv::match_(1, 2), inv::gr_u00f6_u00dfe(21), inv::nul().len());
    val p = inv::swapPoint({ x: 1, y: 2 });
    std::println("{} {} {}", p.x, p.y, inv::one() + inv::two());
}
