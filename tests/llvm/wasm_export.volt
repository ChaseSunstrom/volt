// an export fn is the host's to call: a WebAssembly module exports each under its name, with memory and
// _start, and none of std's (memcpy and the like). selfhost.rs calls add once main has run (wasm)
use std::io;

var total: i32 = 0;

export fn add(n: i32) -> i32 {
    total += n;
    return total;
}

fn main() -> void {
    total = 40;
    std::println("main left {}", total);
}
