// each field of a class template's instance is what C++ has in it: one with more to its layout than
// its fields (bit-fields, an anonymous union, a [[no_unique_address]] member, a virtual destructor)
// is held by handle, and C++ reads its fields; the others are Volt structs
use std::io;
use { "cpp_template_layout.hpp" } as cpp;

fn main() -> void {
    val f = cpp::lay::make_flags();
    std::println("flags {} {} {} {}", f.v, f.a, f.b, f.w);
    std::println("  C++ {} {} {} {}", cpp::lay::flags_v(&f), cpp::lay::flags_a(&f), cpp::lay::flags_b(&f), cpp::lay::flags_w(&f));
    val w = cpp::lay::make_few();
    std::println("few {} {}, C++ {} {}", w.count, w.tail, cpp::lay::few_count(&w), cpp::lay::few_tail(&w));
    val e = cpp::lay::make_either();
    std::println("either {} {} {}, C++ {} {}", e.tag, e.i, e.w, cpp::lay::either_i(&e), cpp::lay::either_w(&e));
    val m = cpp::lay::make_mat();
    std::println("mat {} {}, C++ {} {}", m.b, m.k, cpp::lay::mat_b(&m), cpp::lay::mat_k(&m));
    val a = cpp::lay::make_at();
    std::println("at {} {}, C++ {}", a.tag, a.w, cpp::lay::at_w(&a));
    val s = cpp::lay::make_shared();
    std::println("shared {}, C++ {}", s.v, cpp::lay::shared_v(&s));
    val n = cpp::lay::make_node();
    std::println("node {} {}, C++ {} {}", n.d, n.e, cpp::lay::node_d(&n), cpp::lay::node_e(&n));
    val r = cpp::lay::make_ref();
    std::println("ref {} {}, C++ {} {}", *r.r, r.n, cpp::lay::ref_r(&r), cpp::lay::ref_n(&r));
    val p = cpp::lay::make_ptrs();
    std::println("ptrs {} {}, C++ {} {}", *(p.q[1] ?? @panic("null")), p.n, cpp::lay::ptrs_q1(&p), cpp::lay::ptrs_n(&p));
    var l = cpp::lay::make_plain();
    l.s[2] += 1; // (Volt's own field: C++ sees it)
    std::println("plain {} {} {}, C++ {} {} {}", l.v, l.s[2], l.n, cpp::lay::plain_v(&l), cpp::lay::plain_s2(&l), cpp::lay::plain_n(&l));
}
