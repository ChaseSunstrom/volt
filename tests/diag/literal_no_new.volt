// A literal that leaves a field out names the type's own new() when it has one, with its arguments
// elided when it takes some; std's T::new(value), which boxes any value, is no way to make it
use std::mem;

struct plain {
    x: i32;
    y: i32;
}

struct made {
    x: i32;
}

attach fn new(static this: made, x: i32) -> made {
    return { x };
}

fn a() -> void {
    val p: plain = { x: 1 };
}

fn b() -> void {
    val m: made = {};
}

fn main() -> void {
}
