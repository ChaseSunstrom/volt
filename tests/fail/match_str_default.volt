// arms that are strings never cover every str: the error asks for a default, not for a length
fn f(s: str) -> i32 {
    return match (s) {
        "a" => 1,
        "b" => 2,
    };
}
fn main() -> void {
    f("a");
}
// error: match on str needs a default arm
