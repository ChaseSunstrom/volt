// a library whose types need an assembly that isn't there: what doesn't need it is imported
// expect: 11 42
use std::io;
use dotnet { "Lib.dll" } as lib;

fn main() -> void {
    std::println("{} {}", lib::Cart::new().Weigh(7), lib::Tools::Twice(21));
}
