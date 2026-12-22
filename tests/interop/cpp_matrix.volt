// a matrix keeps its shape and its methods, as a class held by handle; a container is a std::vec
use std::io;
use { "cpp_matrix.hpp" } as cpp;

fn main() -> void {
    val m = cpp::mx::m23::new();
    std::println("{} {} {} {}", m.rows(), m.cols(), m.size(), m.get(1, 0));
    val t = m.transposed();
    std::println("{} {} {}", t.rows(), t.cols(), t.get(2, 1));
    val r = cpp::mx::ramp();
    std::println("{}", cpp::mx::corner(&r));
    val xs = cpp::mx::upto(3);
    std::println("{} {}", xs.len, xs.items()[2]);
}
