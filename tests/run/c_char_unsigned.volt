// a character constant past 127 where char is unsigned (as arm64 Linux has it): C's own value
// flags: --cc -funsigned-char
use std::io;
use { "c_constants.h" } as c;

fn main() -> void {
    std::println("{} {}", c::HIGH_CHAR, c::high_char());
}
// expect: 255 255
