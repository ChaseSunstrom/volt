// a C header's types however it spells them: typedefs through names reserved to C, array
// parameters, __mode__, a packed enum, a length worked out with sizeof, __typeof__, a function type
use std::io;
use { "c_type_words.h" } as c;

extern "C" fn plus(a: i32, b: i32) -> i32 {
    return a + b;
}

fn main() -> void {
    var s: c::set_type = {};
    s.bits[1] = 6;
    std::println("{} {}", c::set_word(&s, 1), @sizeof(c::wide_int));
    var id: c::id_type = {};
    c::fill_id(&id[0], 3);
    std::println("{} {}", id[0], id[15]);
    var w: c::with_lengths = { n: 7, s: c::S_TWO };
    std::println("{} {} {} {}", w.name.len, w.n, @sizeof(c::with_lengths), @sizeof(c::small));
    var xs: i32[3] = { 4, 5, 6 };
    std::println("{} {}", c::sum_all(3, &xs[0]), c::first_of(&xs[0]));
    val f: c::op_fn = plus;
    std::println("{} {}", c::run_op(f, 2, 3), c::run_op(plus, 4, 5));
    // C's own: a signal set, a conversion state
    var set: c::sigset_t = {};
    c::sigemptyset(&set);
    c::sigaddset(&set, c::SIGTERM);
    std::println("{} {}", c::sigismember(&set, c::SIGTERM), c::sigismember(&set, c::SIGINT));
    var state: c::mbstate_t = {};
    std::println("{}", c::mbsinit(&state) != 0);
}
// expect: 6 8
// expect: 3 18
// expect: 56 7 72 1
// expect: 15 4
// expect: 5 9
// expect: 1 0
// expect: true
