// a global whose initializer needs its own value
val a: i32 = b + 1;
val b: i32 = a;

fn main() -> i32 {
    return a;
}
// error: this global is defined in terms of itself
