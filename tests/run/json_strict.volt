// flags: --leak-check
// std::json against RFC 8259 where it was too easy: numbers it doesn't allow, half a surrogate pair
// (which would have made text that isn't UTF-8), a name given twice, and -0
use std::io;
use std::json;

fn show(s: str) -> void {
    val v = std::json::parse(s) catch |e| {
        std::print("{}: no, ", s);
        return;
    };
    std::print("{}: {}, ", s, v.text());
}

fn main() -> !void {
    val bad: str[] = { "01", "-01", "00", "1.", "-.5", ".5", "1.e5", "1e", "1e+", "+1", "-", "--1", "1.5.2", "1-2", "0x10" };
    for (s) in bad {
        show(s);
    }
    std::println("");
    val good: str[] = { "0", "-0", "-0.0", "10", "0.5", "-1.25", "0e0", "1E+2", "[0,-1]" };
    for (s) in good {
        show(s);
    }
    std::println("");
    val halves: str[] = { "\"\\ud800\"", "\"\\udc00x\"", "\"\\ud83d\\u0041\"", "\"\\ud83d\\ude00\"" };
    for (s) in halves {
        val v = try std::json::parse(s);
        val t = v.as_str() ?? "?";
        std::print("{} {} ", t, t.is_utf8());
    }
    std::println("");
    // get and set agree about which one of two members of the same name counts: the last
    var twice = try std::json::parse("{\"a\":1,\"b\":2,\"a\":3}");
    std::print("{} ", twice.get("a").as_num() ?? 0.0);
    twice.set("a", std::json::number(4.0));
    std::println("{} {}", twice.get("a").as_num() ?? 0.0, twice.text());
}
// expect: 01: no, -01: no, 00: no, 1.: no, -.5: no, .5: no, 1.e5: no, 1e: no, 1e+: no, +1: no, -: no, --1: no, 1.5.2: no, 1-2: no, 0x10: no, 
// expect: 0: 0, -0: -0, -0.0: -0, 10: 10, 0.5: 0.5, -1.25: -1.25, 0e0: 0, 1E+2: 100, [0,-1]: [0,-1], 
// expect: � true �x true �A true 😀 true 
// expect: 3 4 {"a":1,"b":2,"a":4}
