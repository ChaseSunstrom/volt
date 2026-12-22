// a C enum is a byte when an attribute says packed, not when an enumerator is called that
// (c_named_packed.h). tests/run/c_named_packed_c.volt runs it through the C backend
use std::io;
use { "c_named_packed.h" } as c;

fn main() -> void {
    val i: c::image = { how: c::packed, then: c::planar };
    std::println("{} {} {}", @sizeof(c::image), c::image_size(), c::image_then(&i));
    val k: c::kinds = { t: c::TINY_B, s: c::SMALL_B, l: c::LITTLE_B, last: 7 };
    std::println("{} {} {}", @sizeof(c::kinds), c::kinds_size(), c::kinds_last(&k));
}
// expect: 8 8 0
// expect: 4 4 7
