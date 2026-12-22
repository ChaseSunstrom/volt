// a default that leaves out the very argument it's for would go on without end
fn f(x: i32 = f()) -> i32 {
    return x;
}

fn main() -> void {
    f();
}
// error: the default of 'x' is a call that leaves it out again, without end
