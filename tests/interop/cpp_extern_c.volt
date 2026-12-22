// what a header declares in extern "C" is imported as what's outside is: a C library's own header,
// compiled as C, read as C++
use std::io;
use { "cpp_extern_c.c" } as c;
use { "cpp_extern_c.hpp" } as cpp;

extern "C" fn plus(x: i32, user: void*) -> i32 {
    return x + *@cast<i32*>(user ?? return 0);
}

fn main() -> void {
    std::println("{} {} {}", cpp::pan_add(1, 2), cpp::pan_single(4), cpp::back::make(8).z);
    // structs by value of each kind the ABI passes its own way
    val p: cpp::pan_spot = { x: 1, y: 2 };
    val q: cpp::pan_spot_t = cpp::pan_move(p, 10);
    std::println("{} {} {}", cpp::pan_sum(p), q.x, q.y);
    val t = cpp::pan_flip({ c: 3, s: 4 });
    val w = cpp::pan_grow({ d: { 1.0, 2.0, 3.0, 4.0 }, n: 5 });
    val m = cpp::pan_mix(1.5, 1 << 40, 'z');
    std::println("{} {} | {} {} {} | {} {} {}", t.c, t.s, w.d[0], w.d[3], w.n, m.f, m.l, m.mark);
    std::println("{} {} {}", @sizeof(cpp::pan_tiny), @sizeof(cpp::pan_wide), @sizeof(cpp::pan_mixed));
    val s: cpp::pan_size = cpp::pan_scale({ w: 2, h: 3 }, 3);
    std::println("{} {}", s.w, s.h);
    // enums, named and not
    std::println("{} {}", cpp::pan_hotter(cpp::pan_heat::PAN_OFF) == cpp::PAN_LOW, cpp::pan_hotter(cpp::PAN_LOW) == cpp::pan_heat::PAN_HIGH);
    std::println("{} {}", cpp::pan_way_of(-3) == cpp::PAN_DOWN, cpp::pan_way_of(3) == cpp::pan_way::PAN_UP);
    std::println("{} {}", cpp::PAN_MAX, cpp::PAN_FLAG);
    // pointers, a callback, text, a type C++ only declares
    var user = 5;
    std::println("{}", cpp::pan_apply(plus, 4, @cast<void*>(&user)));
    var last: cpp::pan_link = { v: 2, next: null };
    val first: cpp::pan_link = { v: 1, next: &last };
    std::println("{} {}", cpp::pan_total(&first), cpp::pan_length("four"));
    val o = cpp::pan_oven_new(180) ?? return;
    std::println("{}", cpp::pan_oven_heat(&o));
    cpp::pan_oven_free(&o);
    // a function with C's ...
    std::println("{} {}", cpp::pan_each(3, 1, 2, 3), cpp::pan_each(0));
    // a struct and a function of one name
    var n: cpp::pan_tally = { count: 0 };
    std::println("{} {}", cpp::pan_tally("abc", &n), n.count);
    // variables, and macros using what the block declares
    *cpp::pan_counter() += 6;
    cpp::pan_origin().x = 70;
    std::println("{} {} {} {}", *cpp::pan_counter(), cpp::pan_limit(), cpp::pan_origin().x, cpp::pan_origin().y);
    std::println("{} {}", cpp::PAN_ADD3(1, 2, 3), cpp::PAN_PAST(1));
    std::println("{} {}", cpp::pan_over(3), cpp::pan_over(3.5));
    // in a namespace
    val b: cpp::grill::bar = { x: 1.0, y: 2.0 };
    val d: cpp::grill::bar_t = cpp::grill::twice(b);
    val e = cpp::grill::thrice({ x: 1.0, y: 2.0 });
    std::println("{} {} {} {}", cpp::grill::grill_dot(b, d), cpp::grill::grill_unit().x, cpp::grill::SIDES, cpp::grill::grill_side(cpp::grill::side::SIDE_B));
    std::println("{} {} {}", d.y, e.y, @sizeof(cpp::grill::bar) == @sizeof(cpp::grill::bare));
}
