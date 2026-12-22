// a method the type doesn't have, though another type does: vec's is push, and a method of one
// instance of a generic type says which
attach fn joined(this: std::vec<str>&) -> usize { return this.len; }

fn first(v: std::vec<i32>&) -> void { v.append(1); }
fn second(v: std::vec<i32>&) -> void { v.joined(); }
fn third(n: i32) -> void { n.append("a"); }
fn main() -> void {}
