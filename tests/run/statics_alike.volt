// two types' static fns of one name, parameters and result, and a method beside a static fn whose
// parameter is its receiver's type
struct a { n: i32; }
struct b { n: i32; }

attach fn count(static this: a, s: str) -> i32 { return 1; }
attach fn count(static this: b, s: str) -> i32 { return 2; }
attach fn size(this: a&) -> i32 { return this.n; }
attach fn size(static this: b, x: a&) -> i32 { return x.n * 2; }

fn main() -> i32 {
    var x: a = { n: 10 };
    return a::count("") + b::count("") + x.size() + b::size(&x);
}
// exit: 33
