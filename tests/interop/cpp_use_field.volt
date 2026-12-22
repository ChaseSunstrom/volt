// the fields of a class worked out per use, by their getters and by their names
use std::io;
use { "cpp_use_field.hpp" } as cpp;

fn main() -> void {
    val m = cpp::ages();
    for (kv) in m {
        std::println("{} {}", kv.first(), kv.second());
    }
    for (kv) in m {
        std::println("{} {}", kv.first, kv.second);
    }
}
