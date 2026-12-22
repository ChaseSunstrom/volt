// parts that leave a value out aren't enough: a hole between ranges, a tuple nothing names, a guard,
// a nested variant and a longer slice
enum side {
    L,
    R,
}
enum shape {
    DOT: side,
    LINE: (side, bool),
}

fn hole(x: u8) -> i32 {
    return match (x) { 0..=127 => 1, 129..=255 => 2 };
}
fn ends(x: i8) -> i32 {
    return match (x) { -127..=127 => 1 };
}
fn pair(a: side, b: bool) -> i32 {
    return match ((a, b)) { (.L, _) => 1, (.R, true) => 2 };
}
fn guarded(x: bool) -> i32 {
    return match ((x, x)) { (true, _) => 1, (false, y) if y => 2 };
}
fn nested(x: shape) -> i32 {
    return match (x) { .DOT(_) => 1, .LINE(.L, _) => 2, .LINE(.R, false) => 3 };
}
fn longer(xs: bool[..]) -> i32 {
    return match (xs) { [] => 0, [_] => 1, [true, ..] => 2, [false, true, ..] => 3 };
}
fn main() -> void {}
// error: match on u8 needs a default arm
// error: match on i8 needs a default arm
// error: match on (side, bool) needs a default arm
// error: match on (bool, bool) needs a default arm
// error: match doesn't handle LINE
// error: match doesn't handle a slice of length 2
