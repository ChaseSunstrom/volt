// a release build checks a narrowed optional that something else set to null, too: with a trap
struct holder {
    n: i64?;
}

@attributes([@noinline])
fn clear(h: holder&) -> void {
    h.n = null;
}

fn main() -> i32 {
    var h: holder = { n: 3 };
    if (h.n) {
        clear(&h);
        if (h.n == 3) {
            return 1;
        }
        return 2;
    }
    return 0;
}
// flags: --release
// exit: 132|133
