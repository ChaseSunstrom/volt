// a branch that sets its narrowed optional back to null reads a null one after that, and stops there,
// as .value does (it used to read what the value left behind)
use std::io;

fn main() -> void {
    var o: i32? = 5;
    if (o) {
        std::println("{}", o);
        o = null;
        o = 6;
        o += 1;
        std::println("{}", o);
        o = null;
        std::println("{}", o);
    }
}
// exit: 101
// expect: 5
// expect: 7
// expect-stderr: narrow_changed.volt:14:28: panic: unwrapped a null value
