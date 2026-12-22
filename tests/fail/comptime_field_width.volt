// a field or element assigned at compile time takes a value of its type, as at run time
struct small {
    n: u8;
}
comptime fn field() -> i32 {
    var s: small = { n: 1 };
    s.n = 300;
    return 0;
}
comptime fn element() -> i32 {
    var xs: u8[2] = { 1, 2 };
    xs[1] = 256;
    return 0;
}
fn elements() -> void {
    val b = element();
}
fn main() -> void {
    val a = field();
    elements();
}
// error: 300 doesn't fit in u8
// error: 256 doesn't fit in u8
