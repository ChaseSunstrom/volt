// an instance whose last argument isn't the default (cell<int, 5> of template <class T, int Tag = 0>)
// is that type, where it was cell<int>: C++ then said it couldn't convert one to the other
use std::io;
use { "cpp_template_tag.hpp" } as cpp;

fn main() -> void {
    val a = cpp::m::v5();
    std::println("{} {}", a.tag(), cpp::m::take(&a));
    val b = cpp::m::w5();
    std::println("{}", b.tag());
    val c: cpp::m::cell<i32> = cpp::m::v0();
    val d: cpp::m::cell<i32> = cpp::m::v00();
    std::println("{} {} {} {}", c.v, c.tag(), d.v, d.tag());
}
