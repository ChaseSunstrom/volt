// what a debugger is told of values that aren't plain structs: an enum's names, a tagged union's tag
// and payloads, an optional's and an error union's parts, a C union's members (golden.rs reads the
// IR's metadata: debug_info_names_enums)
use std::io;
use { "debug_info.h" } as c;

enum color { RED, GREEN = 7 }
enum shape { DOT, CIRCLE: f64, RECT: (i32, i32) }
error oops { BAD }

fn checked(n: i32) -> oops!i32 {
    if (n > 100) {
        return oops::BAD;
    }
    return n;
}

fn main() -> void {
    val paint = color::GREEN;
    val form = shape::RECT(3, 4);
    val maybe: i32? = 5;
    val result = checked(3);
    val either: c::either = { word: 1 };
    std::println("{} {}", maybe ?? 0, either.word);
}
