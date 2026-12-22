// if (o) looks at what an optional holds: moving it takes a binding, which the error names
struct token {
    id: i32;
}
attach fn delete(this: token&) -> void {
}

fn take(t: token) -> void {
}

fn main() -> void {
    val o: token? = { id: 1 };
    if (o) {
        take(o);
    }
}
// error: can't move the token out of 'o': if (o) only looks at it; bind it to move it: if (val v = o)
