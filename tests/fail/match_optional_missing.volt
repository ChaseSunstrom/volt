// a match on an optional covers null and every value in it, and its patterns are of the value's type
enum side { LEFT, RIGHT }

fn no_null(s: side?) -> i32 {
    match (s) {
        .LEFT => { return 1; },
        .RIGHT => { return 2; },
    }
}

fn no_right(s: side?) -> i32 {
    match (s) {
        .LEFT => { return 1; },
        null => { return 2; },
    }
}

fn wrong(x: i32?) -> i32 {
    match (x) {
        "one" => { return 1; },
        default => { return 2; },
    }
}

fn main() -> void {}
// error: match on side? needs arms for null and every value, or a default
// error: mismatched types i32 and str
