// a type that may be an error (!T, E!T) where a builtin takes a type, and !x, a value, where it takes one
use std::io;

error bad { X }

fn main() -> void {
    val no = false;
    std::println("{} {}", @sizeof(!i32) == @sizeof(bad!i32), @alignof(!i64) >= @alignof(i32));
    std::println("{}", @typeinfo(!i32).short_name);
    val p = @cast<!i32*>(@cast<usize>(0));
    std::println("{} {} {}", p == null, @cast<i32>(!no), @cast<u8>((!no)));
}
// expect: true true
// expect: !i32
// expect: true 1 1
