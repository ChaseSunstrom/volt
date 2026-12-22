// an instance whose last argument isn't the default (cell<int, 5> of template <class T, int Tag = 0>)
// is that type, where it was cell<int>: C++ then said it couldn't convert one to the other. Nor is a
// box<char> a box<signed char>, or a box<long long> a box<long>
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
    val e = cpp::m::chars();
    val f = cpp::m::longs();
    val g = cpp::m::wide();
    val h = cpp::m::nested();
    std::println("{} {} {} {}", cpp::m::take_chars(&e), cpp::m::take_longs(&f), cpp::m::take_wide(&g), cpp::m::take_nested(&h));
    val i: cpp::m::box<i32> = { a: 20, n: 1 };
    std::println("{} {} {}", e.n, g.a, cpp::m::take_ints(&i));
    var k = cpp::m::make_holds();
    k.b.n += 10;
    std::println("{} {} {}", k.b.a, k.k, cpp::m::take_holds(&k));
}
