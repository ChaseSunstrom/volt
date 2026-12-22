// a Kotlin library of the everyday kind (tests/interop.rs, inventory): see inventory.kt
// expect: möbel 0 1
// expect: error.PANIC(shop.BadName: bad name)
// expect: naïve (at the back, 0) -
// expect: 4 true
// expect: «héllo 😀» hé "q" {} $x
// expect: 1:2 42 6
// expect: 2 1 3
// expect: [a][b][ç]
use std::io;
use std::string;
use { "inventory.kt" } as inv;

fn main() -> void {
    var v = inv::Inventory::new("möbel");
    val tags: str[2] = { "a", "ß" };
    std::println("{} {} {}", v.title(), v.add("bolt", 1.5, inv::Place::SHELF, tags[..]), v.add("naïve", 2.5, inv::Place::BACK, tags[0..0]));
    std::println("{}", v.try_add("", 1.0, inv::Place::SHELF, tags[..]));
    std::println("{} {}", v.name(1) ?? std::string::from("-"), v.name(2) ?? std::string::from("-"));
    std::println("{} {}", v.total(), v.delete_(0));
    std::println("{} {}", inv::quote("héllo 😀"), inv::MOTTO);
    std::println("{} {} {}", inv::match_(1, 2), inv::gr_u00f6_u00dfe(21), inv::nul().len());
    val p = inv::swapPoint({ x: 1, y: 2 });
    std::println("{} {} {}", p.x, p.y, inv::one() + inv::two());
    for (s) in inv::split("a,b,ç").items() {
        std::print("[{}]", s);
    }
    std::println("");
}
