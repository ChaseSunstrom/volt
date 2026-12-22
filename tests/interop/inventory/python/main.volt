// a Python module of the everyday kind (tests/interop.rs, inventory): see inventory.py
// expect: möbel 2 0 1
// expect: naïve 5 7 ß true
// expect: true 8 true
// expect: «héllo 😀» hé "q" {} 😀
// expect: 1:2 42 6
// expect: [a][b][ç] 3 yes -
use std::io;
use std::string;
use { "inventory.py" } as inv;

fn main() -> void {
    var v = inv::Inventory::new("möbel");
    std::println("{} {} {} {}", v.title(), v.limit(), v.add("bolt", 1.5, inv::Place::SHELF), v.add("naïve", 2.5, inv::Place::BACK));
    v.map_prices(|| (x: f64) -> f64 { return x * 2.0; });
    val it = v.find("naïve");
    std::println("{} {} {} {} {}", it.name(), it.price(), it.match_(), it.tags().at(1).as_str(), it.place() == inv::Place::BACK);
    std::println("{} {} {}", v.find("zip").is_null(), v.total(), v.delete_(0));
    std::println("{} {}", inv::quote("héllo 😀"), inv::MOTTO);
    std::println("{} {} {}", inv::match_(1, 2), inv::gr_u00f6_u00dfe(21), inv::nul().len());
    for (s) in inv::split("a,b,ç").items() {
        std::print("[{}]", s);
    }
    val bs: u8[3] = { 1, 2, 3 };
    std::println(" {} {} {}", inv::rev(bs[..])[0], inv::opt(true) ?? std::string::from("-"), inv::opt(false) ?? std::string::from("-"));
}
