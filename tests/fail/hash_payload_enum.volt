// an enum whose variants hold values has a hash only when it derives or attaches one, as with ==
enum shape { DOT, CIRCLE: i32 }
fn main() -> void {
    val s = shape::CIRCLE(2);
    val h = s.hash();
}
// error: shape has no hash: its variants hold values, so put @derive(eq, hash) on it
