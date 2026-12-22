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

enum shape {
    CIRCLE: f64,
    NONE,
}

fn bare_variant() -> void {
    val x: shape = CIRCLE(1.0);
}

fn length(s: str) -> void {
    val n = s.length();
}

struct list {
    len: usize;
}

fn length_field(x: list) -> usize {
    return x.length;
}

fn unwrap(x: i32?) -> void {
    val n = x.unwrap();
}

fn main() -> void {
    c_types(1, 2.0);
    prints();
    null_();
    call_cast(1.0);
    undeclared(1);
    bare_variant();
    length("a");
    length_field({ len: 1 });
    unwrap(1);
}
