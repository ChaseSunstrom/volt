// a match arm's name for an owned payload is that payload where it sits, so the arm can't give it away
struct token {
    id: i32;
}
attach fn delete(this: token&) -> void {}
enum slot {
    FULL: token,
    EMPTY,
}

fn take(s: slot) -> token {
    return match (s) {
        .FULL(t) => t,
        .EMPTY => @panic("empty"),
    };
}
fn main() -> void {}
// error: can't move a token out of a field, element or reference
