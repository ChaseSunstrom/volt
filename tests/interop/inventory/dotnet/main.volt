// a C# library of the everyday kind (tests/interop.rs, inventory): see Inventory.cs
// expect: möbel ß 0 1
// expect: naïve 5 7 8 true
// expect: false true true
// expect: «héllo 😀» hé "q" {} 😀
// expect: 12x 42 3
// expect: 2 1 5
use std::io;
use { "Inventory.cs" } as shop;

fn main() -> void {
    var v = shop::Inventory::new("möbel");
    v.set_Label("ß");
    std::println("{} {} {} {}", v.Title(), v.Label(), v.Add("bolt", 1.5, shop::Place::Shelf), v.Add("naïve", 2.5, shop::Place::Back));
    v.MapPrices(|| (x: f64) -> f64 { return x * 2.0; });
    val it = v.Find("naïve");
    std::println("{} {} {} {} {}", it.Name(), it.Price(), it.fn_(), it.class(), it.Place() == shop::Place::Back);
    std::println("{} {} {}", it.is_null(), v.Find("zip").is_null(), v.Delete(0));
    std::println("{} {}", shop::Inventory::Quote("héllo 😀"), shop::Inventory::Motto());
    std::println("{} {} {}", shop::Inventory::Match(1, 2, "x"), shop::Inventory::Gr_u00f6_u00dfe(21), shop::Inventory::Nul().len());
    val p = shop::Inventory::Swap({ X: 1, Y: 2 });
    val q: shop::Geo_Point = { X: 3.0, Y: 4.0 };
    std::println("{} {} {}", p.X, p.Y, shop::Inventory::Len(q));
}
