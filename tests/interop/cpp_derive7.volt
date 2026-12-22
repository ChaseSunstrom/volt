// overriding virtual methods called name and drop, as what the import makes a subclass from is
use std::io;
use { "derive7.hpp" } as cpp;

struct bolt { n: i32; }

attach cpp::d7::part -> bolt {
    fn name(this, self: cpp::d7::part&) -> std::string { return std::string::from("bolt"); }

    fn drop(this, self: cpp::d7::part&, x: i32) -> i32 { return x * this.n; }

    fn copies(this, self: cpp::d7::part&) -> i32 { return this.n; }
}

struct nut { n: i32; }

attach cpp::d7::part -> nut {
    fn copies(this, self: cpp::d7::part&) -> i32 { return this.n; }
}

fn main() -> void {
    val b: bolt = { n: 7 };
    var p = cpp::d7::part::derive(move b);
    std::println("{}", cpp::d7::told(&p));
    val c: nut = { n: 2 };
    var q = cpp::d7::part::derive(move c);
    std::println("{}", cpp::d7::told(&q));
}
