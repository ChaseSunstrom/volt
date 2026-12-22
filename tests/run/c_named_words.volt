// a C name that's a Volt word (match, in, error) gets a _ after it: structs, members, bitfields,
// functions, parameters (this isn't a receiver), enumerators, typedefs and macros
use std::io;
use { "c_named_words.h" } as c;

fn main() -> void {
    var m: c::match_ = { in_: 2 };
    m.fn_.use_ = 3;
    std::println("{} {} {}", m.in_, c::copy_(&m), c::move_(6, 7));
    val t: c::trait_ = c::error_;
    std::println("{} {} {}", t, c::val_, c::var_);
    var b: c::error_bits = {};
    c::error_bits_set_namespace(&b, 5);
    c::error_bits_set_catch(&b, 17);
    std::println("{} {}", c::error_bits_get_namespace(&b), c::error_bits_get_catch(&b));
}
// expect: 2 5 42
// expect: 42 3 4
// expect: 5 17
