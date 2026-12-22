// functions of a type a system header has a function of the same name beside: struct stat and stat()
use std::io;
use { "cpp_same_name_unix.hpp" } as cpp;
fn main() -> void {
    val s = cpp::stat_sized(5);
    std::println("{}", cpp::stat_size(&s));
}
