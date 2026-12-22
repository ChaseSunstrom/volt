// a closure is called through its type, which has no defaults: one written on it can't be used
fn main() -> void {
    val f = || (x: i32, y: i32 = 3) -> i32 { return x + y; };
    f(1, 2);
}
// error: a closure's parameter can't have a default
