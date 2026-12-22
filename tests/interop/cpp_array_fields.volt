// a C++ class's array members are its Volt struct's fields, laid out as C++ has them; a class held
// by handle for another reason has no accessor for one, and @cpp reads it
use std::io;
use { "cpp_array_fields.hpp" } as cpp;

fn main() -> void {
    var x = cpp::arr::make();
    std::println("{} {} {} {}", x.name[0], x.m[1], x.grid[1][2], x.n);
    std::println("{} {} {}", x.c[0], x.cells[1].v, *(x.at[1] ?? @panic("null")));
    x.m = { 0.5, 0.25, 0.25 };
    x.grid[0][1] = 0.0;
    x.cells[1].v = 1;
    std::println("{}", cpp::arr::total(&x));
    val y = cpp::arr::grow(x);
    std::println("{} {} {}", y.m[2], y.grid[1][2], y.name.len);
    var t = cpp::arr::three();
    t.v[0] = 10;
    std::println("{} {}", t.sum(), t.tag[1]);
    val h = cpp::arr::named::new();
    std::println("{} {}", h.name(), @cpp<i32>("((arr::named *){0})->xs[1]", h.cpp));
}
