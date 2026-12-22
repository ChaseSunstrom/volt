// a C++ type and a function (or variable, macro or field) of one name are both imported: the name is the
// type where a type goes and the function where a call does, as C's import has it
use std::io;
use { "cpp_same_name.hpp" } as cpp;

attach fn thrice(this: cpp::ledger&) -> i32 {
    return this.a * 3;
}

fn main() -> void {
    val l: cpp::ledger = { a: 1 };
    val g: cpp::grade = cpp::grade::GRADE_B;
    val v: cpp::gauge = { q: 4 };
    val p = cpp::parcel::new("four");
    std::println("{} {} {}", cpp::ledger(l.a), cpp::grade(), cpp::slab(5));
    std::println("{} {} {}", l.twice(), l.thrice(), cpp::GRADE_B == g);
    std::println("{} {} {}", p.len(), cpp::parcel(&p), cpp::parcel::count());
    std::println("{}", cpp::all_of(l, g, cpp::make_slab(3), v, &p));
    cpp::gauge().q += 1;
    val quota: cpp::quota = { q: 5 };
    val bumped: cpp::bumped = { m: 6 };
    std::println("{} {} {} {}", cpp::gauge().q, quota.q, bumped.m, cpp::bumped(2));
    val shared = cpp::shared_parcel() ?? return;
    std::println("{} {}", cpp::wrap(1).len(), shared.len());
    val d: cpp::depot::ledger = { d: 1.5 };
    std::println("{} {}", cpp::depot::ledger(3.0), cpp::depot::doubled(d));
    val s: cpp::shelf = { slot: { x: 3 }, mode: cpp::shelf_mode::SHUT, n: 1 };
    std::println("{} {} {}", s.slot.x, cpp::shelf_sum(s), cpp::slot_x(s.slot));
    val ls = cpp::ledgers(4);
    std::println("{} {}", ls.len, cpp::total(ls.items()));
    std::println("{} {} {}", cpp::pick(l), cpp::pick(v), cpp::same(l).a);
    val r: cpp::random = cpp::seeded(12);
    std::println("{}", r.seed);
    var k = cpp::keeper::new();
    k.set_l({ a: 5 });
    std::println("{} {} {}", k.get().a, k.p().len(), k.go(l));
}
