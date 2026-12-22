// the marks line up under text whose characters take two columns, or none (a combining accent)
fn f(a: str, b: i32) -> void {
}

fn cjk() -> void {
    f("日本語", "x");
}

fn combining() -> void {
    f("café", "x");
}

fn emoji() -> void {
    f("🚀", "x");
}

fn main() -> void {
    cjk();
    combining();
    emoji();
}
