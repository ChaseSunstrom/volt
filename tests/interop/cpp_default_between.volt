// a class template's default argument counts whichever declaration has it: Volt passes the
// parameters before it, C++ fills in the rest
use std::io;
use { "cpp_default_between.hpp" } as cpp;

fn fill(b: cpp::between::box<i32>&) -> void {
    b.add(1);
}

fn main() -> void {
    var b = cpp::between::box<i32>::new(4);
    fill(&b);
    cpp::between::bump(&b);
    std::println("{} {}", b.get(), b.size());
    var c = cpp::between::make(7);
    fill(&c);
    std::println("{}", c.get());
    var d = cpp::between::box<f64>::new(0.5);
    d.add(1.0);
    std::println("{} {}", d.get(), d.size());
    val r: cpp::between::ring<i32> = {};
    std::println("{} {}", r.room(), cpp::between::room(&r));
}
