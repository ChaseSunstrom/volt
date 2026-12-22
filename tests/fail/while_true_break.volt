// a break leaves while (true) for the code after it, so the fn can reach its end
fn f(n: i32) -> i32 {
    while (true) {
        if (n > 0) {
            break;
        }
    }
}
fn main() -> void {
    f(1);
}
// error: 'f' can reach its end without returning a i32
