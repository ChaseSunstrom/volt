// two fns no call could tell apart, called or not
fn f(a: i32) -> void {}
fn f(b: i32) -> void {}

struct s;
attach fn g(this: s) -> i32 { return 1; }
attach fn g(this: s) -> i32 { return 2; }

attach fn h(static this: s) -> i32 { return 1; }
attach fn h(static this: s) -> i32 { return 2; }

fn main() -> void {}
// error: 'f' is already here with the same parameters and result
// error: 'g' is already here with the same parameters and result
// error: 'h' is already here with the same parameters and result
