// two mains (one of another file, say): which one runs would be a guess
fn main() -> i32 {
    return 1;
}

fn main() -> i32 {
    return 2;
}
// error: main_twice.volt:6:4: error: a program has one main, and this is another
// flags: --message-format short
