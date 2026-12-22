// a class with a member of an unnamed struct or enum: libclang names one "(unnamed struct at FILE:4:3)",
// which isn't C++, and made the whole header unusable
use std::io;
use { "cpp_unnamed.hpp" } as cpp;

fn main() -> void {
    val e = cpp::make_event();
    std::println("{} {}", e.type, cpp::event_x(&e));
    val m = cpp::Mode::new();
    std::println("{} {} {}", m.size(), cpp::limit(), cpp::hidden());
}
