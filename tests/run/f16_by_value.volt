// three f16s by value, alone and after a double: x86-64 passes them as a vector of four, which a debug
// build through LLVM stored whole into the parameter's six bytes, over the caller's saved registers
use std::io;

struct tail { a: f64, b: f16[3] }

@attributes([@noinline])
fn scaled(x: f16[3], by: f16) -> f16[3] { return { x[0] * by, x[1] * by, x[2] * by }; }

@attributes([@noinline])
fn moved(t: tail) -> tail { return { a: t.a + 1.0, b: scaled(t.b, 2.0) }; }

// the locals are read again after each call, through the frame pointer the callee gave back
@attributes([@noinline])
fn sum(n: i32) -> f64 {
    val all: f16[4] = { 1.0, 2.0, 3.0, 1000.0 };
    val before = @cast<f64>(n);
    val x = scaled({ all[0], all[1], all[2] }, all[3]);
    val t = moved({ a: before, b: x });
    var rest: f64 = 0.0;
    if (n > 0) {
        rest = sum(n - 1);
    }
    return before + t.a + t.b[0] + t.b[1] + t.b[2] + rest;
}

fn main() -> void {
    std::println("{}", sum(3));
}
// expect: 48016
