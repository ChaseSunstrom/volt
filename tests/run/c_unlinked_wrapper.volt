// a header's functions that nothing calls need no library, the ones Volt reaches through a C
// wrapper (a va_list's, a _Complex's) too: zlib's header read for ZLIB_VERSION alone.
// tests/run/c_unlinked_wrapper_c.volt builds it through the C backend
use std::io;
use { "c_unlinked_wrapper.h" } as c;

fn main() -> void {
    std::println("{}", c::LIB_LEVEL);
}
// expect: 4
