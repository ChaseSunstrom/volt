// a Go package of the everyday kind (tests/interop.rs, inventory): see inv/inv.go
// expect: 0 1
// expect: ERROR(bad name)
// expect: ERROR(full at 2)
// expect: möbel bolt 3 ß false
// expect: true true
// expect: «héllo 😀» hé "q" {}
// expect: 1 2 42 150
// expect: 2 1 10
// expect: [a][b][ç]log line 0
// expect: log line 1
// expect:  7
use std::io;
use { "inv" } as inv;

struct shown {}

attach inv::Logger -> shown {
    fn Log(this, line: str) -> void {
        std::println("log {}", line);
    }
    fn Level(this) -> isize {
        return 7;
    }
}

fn main() -> !void {
    var v = inv::New("mine");
    v.set_Title("möbel");
    val tags: str[2] = { "a", "ß" };
    std::println("{} {}", try v.Add("bolt", 1.5, inv::Place::Shelf, tags[..]), try v.Add("naïve", 2.5, inv::Place::Back, tags[0..0]));
    if (val e = v.Add("", 1.0, inv::Place::Shelf, tags[..])) { std::println("{}?", e); } else |e| { std::println("{}", e); }
    if (val e = v.Add("nut", 1.0, inv::Place::Shelf, tags[..])) { std::println("{}?", e); } else |e| { std::println("{}", e); }
    v.MapPrices(|| (x: f64) -> f64 { return x * 2.0; });
    val it = v.Find("bolt");
    std::println("{} {} {} {} {}", v.Title(), it.Name(), it.Price(), it.Tags().at(1).as_str(), it.is_null());
    std::println("{} {}", v.Find("zip").is_null(), v.Delete(0));
    std::println("{} {}", inv::Quote("héllo 😀"), inv::Motto);
    std::println("{} {} {}", inv::Match(1, 2), inv::Gr_u00f6_u00dfe(21), inv::Cents(1.5));
    val p = inv::SwapPoint({ X: 1, Y: 2 });
    val q: inv::geo::Point = inv::Doubled({ X: 3.0, Y: 4.0 });
    std::println("{} {} {}", p.X, p.Y, inv::GeoLen(q));
    for (s) in inv::Split("a,b,ç").items() {
        std::print("[{}]", s);
    }
    std::println(" {}", inv::RunWith({} as shown, 2));
}
