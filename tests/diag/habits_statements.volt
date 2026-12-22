// statements as other languages write them (one a fn: the parser reports one error an item), and the
// punctuation that's most often forgotten
// flags: --error-limit 0
fn c_declaration() -> void {
    int count = 5;
}

fn c_pointer() -> void {
    const char* name = "a";
}

fn c_static() -> void {
    static int calls = 0;
}

fn typed() -> void {
    count: i32 = 5;
}

fn walrus() -> void {
    count := 5;
}

fn c_array() -> void {
    val a[3]: i32 = { 1, 2, 3 };
}

fn brackets() -> void {
    val a: i32[3] = [1, 2, 3];
}

fn c_for() -> void {
    for (int i = 0; i < 10; i++) {
    }
}

fn no_parens(x: i32) -> void {
    if x == 1 {
    }
}

fn for_in(xs: i32[..]) -> void {
    for x in xs {
    }
}

fn assigns(x: i32) -> void {
    if (x = 2) {
    }
}

fn no_braces(x: i32) -> void {
    if (x == 1)
        f();
}

fn words(a: bool, b: bool) -> void {
    if (a and b) {
    }
}

fn ternary(a: bool) -> i32 {
    return a ? 1 : 2;
}

fn elif(a: bool) -> void {
    if (a) {
    } elif (!a) {
    }
}

fn switch_(a: i32) -> void {
    switch (a) {
    }
}

fn case_(a: i32) -> void {
    match (a) {
        case 1: f();
    }
}

fn named_literal() -> void {
    val p = point { x: 1, y: 2 };
}

fn assigned_field() -> void {
    val p: point = { x = 1, y = 2 };
}

fn cast(a: f64) -> void {
    val b = (int)a;
}

fn macro() -> void {
    println!("hi");
}

fn arrow() -> void {
    val f = (x) => x + 1;
}

fn throws() -> void {
    throw error;
}

fn no_semicolon() -> void {
    f(1, 2)
    f(3);
}

fn no_paren() -> void {
    f(g(1, 2);
}

fn keyword_name() -> void {
    val match = 1;
}

fn power(x: i32) -> i32 {
    return x ** 2;
}

fn power_ok(x: i32, p: i32*) -> i32 {
    return x **p;
}

fn before(x: i32) -> void {
    var n = x;
    ++n;
}

fn half() -> f64 {
    return .5;
}

fn whole() -> f64 {
    return 5.;
}

fn f_string(name: str) -> void {
    std::println(f"hello {name}");
}

fn goto_() -> void {
    goto end;
}

fn by_name() -> void {
    add(a: 1, b: 2);
}

fn nested() -> void {
    struct inner {
        x: i32;
    }
}

fn else_arm(x: i32) -> void {
    match (x) {
        1 => f(),
        else => g(),
    }
}

fn unwrap(x: i32?) -> void {
    if (x) |v| {
        g(v);
    }
}

fn question() -> void {
    f()?;
}

fn same_line() -> i32 { return 1 }

fn main() -> void {
}
