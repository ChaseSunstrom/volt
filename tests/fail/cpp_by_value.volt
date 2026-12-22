// error: lock can't be copied or moved, so it isn't passed by value: pass a reference to it (&x)
// a C++ class that can't be copied passed by value to a call clang works out: the way to pass it
use { "cpp_by_value.hpp" } as cpp;

fn main() -> void {
    val l = cpp::lock::new(4);
    val fine = cpp::reader::sum(&l, &l);
    val bad = cpp::reader::sum(l);
}
