// a type worked out from itself: a parameter's, a result's, a comptime fn's
fn arg(x: @typeof(arg(1))) -> i32 { return 3; }
fn res(x: i32) -> @typeof(res(1)) { return 3; }
comptime fn up(n: i32) -> type { return @typeof(up(n + 1)); }

fn main() -> void {
    val x: up(1) = 1;
}
// error: this type is worked out from itself
