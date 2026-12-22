// every broken item is reported in one run: after an error the parser skips to the next item
fn first() -> i32 {
    return 1 +;
}

fn fine() -> i32 {
    return 2;
}

struct point {
    x: i32
    y: i32;
}

namespace geo {
    fn area(w: i32, h: i32) -> i32 {
        return w * h
    }

    fn ok() -> i32 { return 3; }
}

fn main() -> void {
    val x = ;
}

// a type and a test are items too: what's wrong in them is said, and so is what follows
type broken = ;
type also_broken = 1 +;

test "t" {
    val y = ;
}

fn unclosed() -> void {
    if (true) {

type after = u32;
