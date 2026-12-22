// a header read as $CXX reads it: with the C++ library its -stdlib= names (and that one linked),
// and the macros its -D defines
use std::io;
use cpp { "cpp_cxx_flags.hpp" } as cpp;

fn main() -> void {
    std::println("{} {}", cpp::flags::library(), @sizeof(cpp::flags::sized) / 4);
    val v: i32[3] = { 1, 2, 3 };
    std::println("{}", cpp::flags::joined(v[..]));
}
