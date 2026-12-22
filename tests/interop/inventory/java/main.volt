// a Java library of the everyday kind (tests/interop.rs, inventory): see shop/Inventory.java
// expect: möbel 0 1
// expect: error.THROWN(shop.Inventory$BadName: schlechter Name: ß)
// expect: naïve 2.5 7 at the back
// expect: true true
// expect: item 0 bolt 2
// expect: item 1 naïve 0
// expect: «héllo 😀» hé "q" {} 😀
// expect: 7 4 6
// expect: 1:2 42
// expect: 2 1 10
use std::io;
use { "shop/Inventory.java", "shop/Item.java", "shop/Place.java", "shop/Point.java", "shop/geo/Point.java" } as shop;

fn main() -> !void {
    var v = shop::Inventory::new("möbel");
    val tags: str[2] = { "a", "ß" };
    std::println("{} {} {}", v.title(), try v.add("bolt", 1.5, shop::Place::SHELF, tags[..]), try v.add("naïve", 2.5, shop::Place::BACK, tags[0..0]));
    std::println("{}", v.add("", 1.0, shop::Place::SHELF, tags[..]));
    val it = v.get("naïve");
    std::println("{} {} {} {}", it.name(), it.price(), it.match_(), it.place().label());
    std::println("{} {}", v.get("zip").is_null(), v.delete_(0));
    val all = v.all();
    for (i) in all.items() {
        std::println("item {} {} {}", i.id(), i.name(), i.tags().len);
    }
    std::println("{} {}", shop::Inventory::quote("héllo 😀"), shop::Inventory::MOTTO());
    std::println("{} {} {}", shop::Inventory::quote("a\0b").len(), shop::Inventory::length("a\0😀"), shop::Inventory::nul().len());
    std::println("{} {}", shop::Inventory::match_(1, 2), shop::Inventory::gr_u00f6_u00dfe(21));
    val p0 = shop::Point::new(1, 2);
    val p = shop::Inventory::swap(&p0);
    var q = shop::geo_Point::new(3.0, 4.0);
    q.scale(2.0);
    std::println("{} {} {}", p.x(), p.y(), shop::Inventory::len(&q));
}
