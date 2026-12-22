// the names of C types: a tag of the header's own stays, though a typedef reaches it through one of
// the library's private names (glibc's union sigval), and a struct with no tag has its typedef's
// name wherever it turns up: a constant's type, an array's, a macro's (c_type_names.h)
use std::io;
use { "c_type_names.h" } as c;

fn main() -> void {
    val v: c::value = { whole: 5 };
    val same: c::value_t = v;
    val m: c::mode = c::MODE_ON;
    val also: c::mode_e = m;
    std::println("{} {}", same.whole, also as i32);
    val s: c::set_t = { bits: 2 };
    val f: c::file = { fd: 3 };
    std::println("{} {}", s.bits, f.fd);
    std::println("{} {}", c::origin, c::corners[1].y);
    std::println("{} {}", c::ZERO_PT.y, c::SECOND->x);
    std::println("{}", c::levels[1] as i32);
    val p: c::point_t = { x: 1, y: 2 };
    val q: c::point_t = c::EITHER(c::ZERO_PT, p);
    std::println("{}", q);
}
// expect: 5 1
// expect: 2 3
// expect: c::point_t { x: 5, y: 6 } 4
// expect: 9 3
// expect: 9
// expect: c::point_t { x: 1, y: 2 }
