// @typeof takes a global var, its field or a call outside a fn's body too: a global's type, a struct's
// field, a signature, a comptime fn
use std::io;

struct point { x: u16; y: f64 = 0.0; }

val limit: i64 = 5;
var count: u16 = 5;
var origin: point = { x: 1 };
var table: i32[4] = {};

val a: @typeof(count) = 6;
val b: @typeof(origin.x) = 7;

struct row {
    c: @typeof(limit);
    d: @typeof(origin.y);
    e: @typeof(table[0]);
    f: @typeof(table);
    g: @typeof(half(1));
}

fn half(n: i32) -> f32 { return @cast<f32>(n) / 2.0; }

fn next(n: @typeof(count)) -> @typeof(origin.y) { return @cast<f64>(n) + 1.5; }

comptime fn twice() -> type {
    return struct {
        lo: @typeof(count);
        hi: @typeof(origin.x);
    };
}

// a compile-time value goes first, and mixes with one that isn't
comptime fn names() -> str {
    val local: i64 = 2;
    val count: f64 = 1.0;
    return @typeinfo(@typeof(local)).short_name + " " + @typeinfo(@typeof(count)).short_name + " " + @typeinfo(@typeof(origin.y + count)).short_name;
}

fn main() -> void {
    std::println("{} {}", @typeinfo(@typeof(a)).short_name, @typeinfo(@typeof(b)).short_name);
    comptime for (f) in @typeinfo(row).fields {
        std::println("{} {}", f.name, @typeinfo(f.field_type).short_name);
    }
    std::println("{} {}", next(2), @sizeof(twice()));
    std::println("{}", names());
}
// expect: u16 u16
// expect: c i64
// expect: d f64
// expect: e i32
// expect: f i32[4]
// expect: g f32
// expect: 3.5 4
// expect: i64 f64 f64
