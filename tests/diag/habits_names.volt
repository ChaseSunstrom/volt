// names other languages have, where Volt has another
fn c_types(a: int, b: float) -> void {
}

fn prints() -> void {
    printf("%d\n", 1);
}

fn null_() -> void {
    val p: i32* = NULL;
}

fn call_cast(a: f64) -> void {
    val b = i32(a);
}

fn undeclared(x: T) -> void {
}

fn main() -> void {
    c_types(1, 2.0);
    prints();
    null_();
    call_cast(1.0);
    undeclared(1);
}
