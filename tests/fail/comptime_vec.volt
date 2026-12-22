// a std container holds a pointer, which has no value at compile time: the error is where it's made
comptime fn count() -> i32 {
    var v: std::vec<i32> = {};
    return 2;
}
fn main() -> void {
    comptime val n = count();
}
// error: a std::vec<i32> can't be made at compile time
