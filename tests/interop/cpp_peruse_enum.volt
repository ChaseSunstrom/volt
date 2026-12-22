// an enum reaches a call clang works out as the C++ enum it is, and an object held by handle as its
// address where C++ wants a pointer
use std::io;
use { "cpp_peruse_enum.hpp" } as cpp;

fn main() -> void {
    std::println("{} {}", cpp::MODE_CODE(cpp::FAST), cpp::after(1, cpp::mode::SLOW));
    std::println("{} {}", cpp::code(cpp::FAST), cpp::code(cpp::shade::LIGHT));
    var m = cpp::SLOW;
    std::println("{} {}", cpp::speed_up(&m), m == cpp::FAST);
    std::println("{}", cpp::first(&m));
    var l: cpp::label = {};
    l.set_text("four");
    std::println("{} {}", cpp::label_length(&l, 1, 2.5), cpp::both(&l, &l, 1));
}
