// Code written the way of another language (C, C++, Rust, Zig, Go, Python, JavaScript), recognized by
// the parser where it can't be Volt, so the error says how Volt writes it: `int x = 5;`, `x := 5;`,
// `for i in xs {`, `if x == 1 {`, `a ? b : c`, `class foo`, `&i32`; and the names those languages have
// where Volt has another (int, printf, nullptr), for the checker's `unknown name` (suggest.volt).
use std::mem;

// is w one of these words, which spaces separate?
fn one_of(w: str, words: str) -> bool {
    var i: usize = 0;
    while (i < words.len) {
        var j = i;
        while (j < words.len && words[j] != ' ') {
            j += 1;
        }
        if (words[i..j] == w) {
            return true;
        }
        i = j + 1;
    }
    return false;
}

// the Volt type another language's type name stands for (int is i32), or none
fn foreign_type(name: str) -> str? {
    if (one_of(name, "int int32 int32_t Int Int32 integer")) { return "i32"; }
    if (one_of(name, "long int64 int64_t Int64")) { return "i64"; }
    if (one_of(name, "short int16 int16_t")) { return "i16"; }
    if (one_of(name, "int8 int8_t")) { return "i8"; }
    if (one_of(name, "unsigned uint uint32 uint32_t UInt rune wchar_t")) { return "u32"; }
    if (one_of(name, "uint64 uint64_t")) { return "u64"; }
    if (one_of(name, "uint16 uint16_t")) { return "u16"; }
    if (one_of(name, "uint8 uint8_t byte char")) { return "u8"; }
    if (one_of(name, "size_t uintptr_t")) { return "usize"; }
    if (one_of(name, "ssize_t ptrdiff_t intptr_t")) { return "isize"; }
    if (one_of(name, "float float32")) { return "f32"; }
    if (one_of(name, "double float64 Float Double number")) { return "f64"; }
    if (one_of(name, "boolean Boolean Bool _Bool")) { return "bool"; }
    if (one_of(name, "String")) { return "std::string"; }
    if (one_of(name, "Void unit")) { return "void"; }
    if (one_of(name, "noreturn")) { return "never"; }
    return null;
}

// how Volt writes the value or function another language calls `name`, or none
fn foreign_name(name: str) -> str? {
    if (one_of(name, "NULL nullptr nil None undefined")) {
        return "Volt's is null";
    }
    if (one_of(name, "True TRUE YES")) {
        return "Volt's is true";
    }
    if (one_of(name, "False FALSE NO")) {
        return "Volt's is false";
    }
    if (name == "self") {
        return "a method's receiver is this: attach fn area(this: rect&) -> f64 { ... }";
    }
    if (one_of(name, "printf puts cout console echo System")) {
        return "to print: use std::io; then std::println(\"{} {}\", a, b);";
    }
    if (one_of(name, "malloc calloc realloc")) {
        return "std::box<T>, std::vec<T> and std::string own memory; C's own comes from its header: use { \"stdlib.h\" } as c;";
    }
    if (name == "sizeof") {
        return "Volt's is @sizeof(T)";
    }
    if (one_of(name, "typeof decltype")) {
        return "Volt's is @typeof(x)";
    }
    if (one_of(name, "static_cast reinterpret_cast const_cast dynamic_cast") || is_primitive(name) || is_primitive(foreign_type(name) ?? "")) {
        return "a cast is x as i32, or @cast<i32>(x)";
    }
    if (one_of(name, "len strlen")) {
        return "a str, an array, a slice and a vec have a field for it: s.len";
    }
    if (name == "range") {
        return "a range is 0..10, or 0..=10 with its end";
    }
    return null;
}

// ---------- looking around the current token ----------

// is there a line break before the current token?
attach fn on_new_line(this: parser&) -> bool {
    if (this.pos == 0) {
        return true;
    }
    val prev = this.toks.at(this.pos - 1).span;
    for (c) in this.src[@cast<usize>(prev.hi)..@cast<usize>(this.span().lo)] {
        if (c == '\n') {
            return true;
        }
    }
    return false;
}

// `expected ';' after 'x'` at the end of the line above, when the current token starts a new line or
// is a '}' (none otherwise): what's missing goes there, not here
attach fn missing_at_line_end(this: parser&, what: str) -> compile_error? {
    if (this.pos == 0 || (!this.on_new_line() && !this.is("}"))) {
        return null;
    }
    val prev = this.toks.at(this.pos - 1).span;
    val after = this.source_of(prev);
    var msg = fmt(if (this.on_new_line()) "expected {} at the end of this line" else "expected {} before the '}'", S(what));
    if (after.len <= 20) {
        msg = fmt2("expected {} after '{}'", S(what), S(after));
    }
    return fail({ file: prev.file, lo: prev.hi, hi: prev.hi }, move msg);
}

// the punctuation n tokens back, or ""
attach fn before(this: parser&, n: usize) -> str {
    if (this.pos < n) {
        return "";
    }
    return punct_of(&(this.toks.at(this.pos - n).tok)) ?? "";
}

// the word n tokens back, or ""
attach fn word_before(this: parser&, n: usize) -> str {
    if (this.pos < n) {
        return "";
    }
    return ident_of(&(this.toks.at(this.pos - n).tok)) ?? "";
}

// is the token n ahead a number, a char or a string?
attach fn is_literal(this: parser&, n: usize = 0) -> bool {
    return is_literal_tok(this.tok_at(n));
}

fn is_literal_tok(t: tok&) -> bool {
    match (*t) {
        .INT(v) => { return true; },
        .FLOAT(v, q) => { return true; },
        .CHAR(c) => { return true; },
        .STR(s) => { return true; },
        default => { return false; },
    }
}

fn is_int_tok(t: tok&) -> bool {
    match (*t) {
        .INT(v) => { return true; },
        default => { return false; },
    }
}

attach fn is_str(this: parser&) -> bool {
    match (*this.tok()) {
        .STR(s) => { return true; },
        default => { return false; },
    }
}

// how many tokens on the ')' is that closes the group token n is inside (the file's end: none does)
attach fn group_end(this: parser&, n: usize) -> usize {
    var depth: usize = 1;
    var k = n;
    while (this.pos + k < this.toks.len - 1) {
        if (this.is_at(k, "(")) {
            depth += 1;
        } else if (this.is_at(k, ")")) {
            depth -= 1;
            if (depth == 0) {
                break;
            }
        }
        k += 1;
    }
    return k;
}

// a declaration as C writes it (`int x`, `const char* s`, `unsigned long n`), from the current token
struct c_decl {
    name: str;
    ty: std::string;  // the type in Volt's words
    known: bool;      // is the type a number's, a char's or a bool's, in C's or Volt's name?
    len: usize;       // how many tokens it is
}

attach fn as_c_decl(this: parser&) -> c_decl? {
    var k: usize = 0;
    var unsigned_ = false;
    while (one_of(ident_of(this.tok_at(k)) ?? "", "const unsigned signed volatile register static") && this.is_ident_at(k + 1)) {
        unsigned_ = unsigned_ || this.is_kw_at(k, "unsigned");
        k += 1;
    }
    val base = ident_of(this.tok_at(k)) ?? return null;
    if (is_keyword(base)) {
        return null;
    }
    k += 1;
    while (one_of(base, "long short unsigned") && one_of(ident_of(this.tok_at(k)) ?? "", "long int") && this.is_ident_at(k + 1)) {
        k += 1;
    }
    var t = S(foreign_type(base) ?? base);
    if (unsigned_ && t.as_str().len > 0 && t.as_str()[0] == 'i') {
        t = fmt("u{}", S(t.as_str()[1..]));
    }
    val known = is_primitive(t.as_str());
    if (base == "char" && this.is_at(k, "*")) {
        t = S("cstr");
        k += 1;
    }
    while (this.is_at(k, "*") || this.is_at(k, "&")) {
        t.push(if (this.is_at(k, "*")) '*' else '&');
        k += 1;
    }
    val name = ident_of(this.tok_at(k)) ?? return null;
    if (is_primitive(foreign_type(name) ?? name) && !known) {
        // the two the other way around, without the ':' (x i32)
        return { name: base, ty: S(foreign_type(name) ?? name), known: true, len: k + 1 };
    }
    return { name: name, ty: move t, known: known, len: k + 1 };
}

// the span of the next n tokens
attach fn span_of(this: parser&, n: usize) -> span {
    return this.span().to(this.toks.at(this.pos + n - 1).span);
}

// ---------- the token an error is about ----------

// a help line for `expected WHAT, found <the current token>`, when the token is another language's
attach fn habit_help(this: parser&, what: str) -> std::string? {
    val w = ident_of(this.tok()) ?? "";
    val p = punct_of(this.tok()) ?? "";
    val last = this.before(1);
    if (what == "a name") {
        if (w == "else" && this.is_at(1, "=>")) {
            return S("the arm for everything else is default => ...");
        }
        if (p == "." && one_of(this.word_before(1), "val var")) {
            return S("match takes an enum apart: match (x) { .CIRCLE(r) => f(r), default => {} }");
        }
        if (p == "<" && this.word_before(1) == "use") {
            return S("a C header is used with use { \"stdio.h\" } as c;");
        }
        if (p == "<" && one_of(this.word_before(1), "struct enum trait type fn")) {
            return S("generic parameters go in front of the declaration: <T: type> struct list { ... }");
        }
        if (this.word_before(1) == "fn" && p != "" && p != "(" && p != "{") {
            return S(OPERATOR_HELP);
        }
        if (is_keyword(w)) {
            return fmt("'{}' is a keyword, so it can't be a name", S(w));
        }
        return null;
    }
    if (what == "a type") {
        if (p == "&" || p == "*") {
            return S("& and * go after the type: i32&, i32*");
        }
        if (p == "[") {
            return S("an array's type is T[N], as in i32[4], and a slice's T[..]");
        }
        if (p == "?") {
            return S("an optional's ? goes after its type: i32?");
        }
        if (p == "=" && last == ":") {
            return S("without a type there's no ':' either: val x = 5;");
        }
        if (p == "{" && last == "->") {
            return S("a fn that returns nothing returns void: -> void");
        }
        if (p == "{" && last == "!") {
            return S("the errors go in front of the !, and what's returned after it: parse_error!i32");
        }
        return null;
    }
    if (what == "an expression") {
        if (p == "[") {
            return S("an array's values go in braces: { 1, 2, 3 }");
        }
        if (p == "." && this.is_at(1, "{")) {
            return S("a literal has only its braces: { x: 1, y: 2 }");
        }
        if (p == "." && is_int_tok(this.tok_at(1)) && this.glued_at(1)) {
            return S("a number has a digit before its '.': 0.5");
        }
        if ((p == "++" || p == "--") && this.is_ident_at(1)) {
            return fmt2("it goes after, as a statement of its own: {}{};", S(ident_of(this.tok_at(1)) ?? "x"), S(p));
        }
        if (p == "+" && (this.is_ident_at(1) || this.is_literal(1) || this.is_at(1, "("))) {
            return S("there's no + sign in front of a value: leave it out");
        }
        if (p == "=" && (last == "==" || last == "!=") && this.glued_at(0)) {
            return S("Volt compares with == and !=");
        }
        if (p == ">" && last == "<" && this.glued_at(0)) {
            return S("Volt writes not equal as !=");
        }
        if (p == "<" && last == ".." && this.glued_at(0)) {
            return S("a range is 0..10, or 0..=10 with its end");
        }
        return null;
    }
    if (what == "'['") {
        return S(ATTRIBUTES_HELP);
    }
    if (what == "'as'") {
        return S("a header's names are reached through one you give it: use { \"stdio.h\" } as c; then c::printf");
    }
    if (what == "a header name string") {
        return S("a header's name is in quotes: use { \"stdio.h\" } as c;");
    }
    if (what == "'->'" && p == "{") {
        return S("an attach block gives a type a trait: attach shape -> rect { ... }; a method of its own is attach fn area(this: rect&) -> f64 { ... }");
    }
    if (what == "'('" && p == "." && this.word_before(2) == "fn") {
        return S(METHOD_HELP);
    }
    if (what == "'('" && this.word_before(1) == "operator") {
        return S(OPERATOR_HELP);
    }
    if (what == "'{'") {
        if (this.word_before(2) == "struct" && (p == ":" || p == "(" || w == "extends" || w == "implements")) {
            return S("a struct has no base: it holds one in a field, and has a trait attached: attach shape -> rect { ... }");
        }
        if (p == "=>" || p == "=") {
            return S("a fn's body goes in braces: { return x; }");
        }
        if (p == "." && this.word_before(2) == "namespace") {
            return S("a namespace in another is a::b");
        }
        if (p == ";" && this.word_before(2) == "namespace") {
            return S("what's in it goes in braces: namespace geo { ... }");
        }
    }
    if (what == "'=>'" && p == "." && this.word_before(1) != "case") {
        return S("a variant's pattern is .CIRCLE(r), or shape::CIRCLE(r)");
    }
    if (what == "'=>'") {
        return S("a match's arm is a pattern, => and what it does, and a ',' goes between two: 1 => f(), default => {}");
    }
    // an expression ended where something else had to follow
    if (w == "and") {
        return S("Volt writes and as &&");
    }
    if (w == "or") {
        return S("Volt writes or as ||");
    }
    if (w == "orelse") {
        return S("Volt writes orelse as ??: x ?? y");
    }
    if (this.word_before(1) == "let" && w != "") {
        return fmt("Volt declares with val, here too: if (val {} = f()) { ... }", S(w));
    }
    if (this.word_before(1) == "not" && (w != "" || p == "(")) {
        return S("Volt writes not as !");
    }
    if (p == "...") {
        return S("a range is 0..10, or 0..=10 with its end");
    }
    val ends = this.is_at(1, ";") || this.is_at(1, ".") || this.is_at(1, ")") || this.is_at(1, ",");
    if ((p == "?" || p == "!") && this.glued_at(0) && ends) {
        return S("try f() passes an error up, and x ?? y is y when x is null (or when it's an error)");
    }
    if (p == "?") {
        return S("an if is a value: if (a) b else c");
    }
    if (p == "." && this.pos > 0 && is_int_tok(&this.toks.at(this.pos - 1).tok) && this.glued_at(0)) {
        return S("a number has a digit after its '.': 5.0");
    }
    if (one_of(this.word_before(1), "f F b u L") && this.is_str() && this.glued_at(0)) {
        return S("a string has no letter in front: std::println(\"{} {}\", a, b) fills in the {}, and std::fmt::format(\"{} {}\", a, b) makes a string of it");
    }
    if (p == "=>") {
        return S(CLOSURE_HELP);
    }
    val name = this.word_before(1);
    if (p == "!" && name != "" && this.glued_at(0) && this.is_at(1, "(")) {
        return S("Volt has no macros: a function is called without the !");
    }
    if (p == "::" && this.is_at(1, "<")) {
        return S("generic arguments go right after the name: std::vec<i32>");
    }
    val members = this.is_at(1, "}") || this.is_literal(1) || (this.is_ident_at(1) && (this.is_at(2, ":") || this.is_at(2, ",")));
    if (p == "{" && name != "" && !is_keyword(name) && members) {
        return fmt("a struct literal has no type in front, it takes the one that's wanted: val v: {} = {{ ... }};", S(name));
    }
    if (p == ":" && what == "']'") {
        return S("a part of it is s[a..b]");
    }
    if (p == ":" && this.before(2) == "(" && this.word_before(3) == "fn") {
        return S(METHOD_HELP); // Go's fn (r: rect) area()
    }
    if (p == ":" && this.before(2) == "(") {
        if (what == "',' or ')'") {
            return S("a call's arguments go by their place, without the parameters' names: f(1, 2)");
        }
        return S(CLOSURE_HELP); // (x: i32) => ...
    }
    if (name == "new" && w != "") {
        return S(NEW_HELP);
    }
    if (p == ")" || p == "]") {
        return fmt("this '{}' closes nothing", S(p));
    }
    if (last == ")" && !this.on_new_line() && (w != "" || this.is_literal()) && this.before(3) == "(") {
        // (i32)a
        val t = this.word_before(2);
        if (is_primitive(t) || foreign_type(t) != null) {
            return fmt("a cast goes after its value: x as {}", S(foreign_type(t) ?? t));
        }
    }
    return null;
}

val ATTRIBUTES_HELP: str = "attributes go in a list in front of a declaration: @attributes([@derive(json)])";
val METHOD_HELP: str = "a method's value is its first parameter, this: attach fn area(this: rect&) -> f64 { ... }";
val OPERATOR_HELP: str = "an operator is attached, without fn: attach operator +(this: vec2, o: vec2) -> vec2 { ... }";
val NEW_HELP: str = "a literal makes a value (val p: point = { x: 1 };), and a std::box<point> holds one on the heap";
val CLOSURE_HELP: str = "a closure says what it captures, then its parameters: |a, b| (x: i32) -> i32 { return x + a; }";

// the second * of x ** 2, where a value starts (x **p multiplies by *p)
attach fn foreign_power(this: parser&) -> compile_error!void {
    if (this.is("*") && this.glued_at(0) && this.before(1) == "*" && this.is_literal(1)) {
        return with_help(fails(this.toks.at(this.pos - 1).span.to(this.span()), "Volt has no power operator"), S("it's x * x, or std::math::pow(x, y) for floats"));
    }
}

// ---------- statements ----------

// a statement that starts as another language's does is an error that says how Volt writes it
attach fn foreign_stmt(this: parser&) -> compile_error!void {
    val w = ident_of(this.tok()) ?? return;
    val sp = this.span();
    if (w == "try" && this.is_at(1, "{")) {
        return with_help(fails(sp, "try takes one expression that can fail, not a block"), S("val x = try f(); passes f's error up, val x = f() catch |e| { ... }; handles it here"));
    }
    if (w == "else") {
        return with_help(fails(sp, "this else has no if"), S("it goes right after the '}' of one"));
    }
    if (w == "static" && this.is_ident_at(1)) {
        return this.foreign_decl();
    }
    if (one_of(w, "struct enum trait namespace use") && this.is_ident_at(1)) {
        return with_help(fail(sp, fmt("{} is for outside functions", S(w))), S("move it above this one"));
    }
    if (is_keyword(w)) {
        return;
    }
    if ((w == "throw" || w == "raise") && (ident_of(this.tok_at(1)) != null || this.is_literal(1))) {
        return with_help(fail(sp, fmt("Volt has no '{}': an error is a value, and it's returned", S(w))), S("return parse_error::EMPTY; from a fn that returns parse_error!T"));
    }
    if (this.is_ident_at(1) || this.is_at(1, "*")) {
        return this.foreign_decl();
    }
    if (this.is_at(1, ":")) {
        if (block_kw(ident_of(this.tok_at(2)) ?? "")) {
            // outer: for (...), a label of C's or Go's
            return with_help(fails(this.span_of(2), "a label is written with its ':' in front"), fmt2(":{} for (x) in xs { ... }, and break :{};", S(w), S(w)));
        }
        // x: i32 = 5; and x := 5;
        var how = fmt("val {}: ... = ...;", S(w));
        if (this.is_at(2, "=")) {
            how = fmt("val {} = ...;", S(w));
        } else if (this.is_ident_at(2) && this.is_at(3, "=")) {
            how = fmt2("val {}: {} = ...;", S(w), S(this.source_of(this.toks.at(this.pos + 2).span)));
        }
        return with_help(fails(sp, "a declaration starts with val (or var, to change it later)"), move how);
    }
    if (this.is_at(1, "{")) {
        if (w == "do" || w == "repeat" || w == "forever") {
            return with_help(fail(sp, fmt("Volt has no '{}' loop", S(w))), S("loop { ... } runs until a break: if (done) { break; }"));
        }
        return;
    }
    var how = "";
    if (one_of(w, "elif elsif elseif")) {
        how = "write else if (...) { ... }";
    } else if (w == "switch") {
        how = "match (x) { 1 => f(), 2 | 3 => g(), default => {} }";
    } else if (w == "foreach") {
        how = "for (x) in xs { ... }";
    } else if (w == "unless") {
        how = "if (!(...)) { ... }";
    } else if (w == "until") {
        how = "while (!(...)) { ... }";
    }
    // (a fn may have one of these names: it's a call unless a block follows)
    if (how == "" || !this.is_at(1, "(")) {
        return;
    }
    val after = this.group_end(2) + 1;
    if (this.is_at(after, "{") || this.is_kw_at(after, "in")) {
        return with_help(fail(sp, fmt("Volt has no '{}'", S(w))), S(how));
    }
}

// two names side by side at the start of a statement or an item: a declaration as another language
// writes it (let x = 1; int x = 5;), a new
attach fn foreign_decl(this: parser&) -> compile_error!void {
    val w = ident_of(this.tok()) ?? return;
    val sp = this.span();
    var name = ident_of(this.tok_at(1)) ?? "x";
    if (this.is_ident_at(1)) {
        if (one_of(w, "let const auto constexpr mut local")) {
            // (let mut x, const int x: the name is the word after mut or the type)
            if (this.is_ident_at(2)) {
                name = ident_of(this.tok_at(2)) ?? name;
            }
            val c = this.as_c_decl(); // const char* x
            if (c) {
                if (this.is_at(c.len, "=")) {
                    name = c.name;
                }
            }
            return fail(sp, fmt("Volt declares with val (or var, to change it later): val {} = ...", S(name)));
        }
        if (w == "new") {
            return with_help(fails(sp, "Volt has no 'new'"), S(NEW_HELP));
        }
        if (w == "goto") {
            return with_help(fails(sp, "Volt has no 'goto'"), S("break :name leaves the loop labeled so, however deep in it (:name for (x) in xs { ... }), and defer runs f(); on every way out"));
        }
        if (w == "delete") {
            return with_help(fails(sp, "Volt has no 'delete'"), S("what a value owns is freed when it goes out of scope, at the end of its block"));
        }
        if (one_of(w, "fun func function def proc") && (this.is_at(2, "(") || this.is_at(2, "<"))) {
            return with_help(fail(sp, fmt("a function is declared with fn, not '{}'", S(w))), fmt("fn {}() -> void { ... }", S(name)));
        }
    }
    val d = this.as_c_decl() ?? return;
    // (a * b; is an expression, if a useless one)
    val kw = if (w == "static") "static var" else "val";
    if (this.is_at(d.len, "=") || (d.known && (this.is_at(d.len, ";") || this.is_at(d.len, "[") || this.is_at(d.len, ",")))) {
        return with_help(fails(this.span_of(d.len), "a declaration is val (or var, to change it later), the name, then its type"), fmt3("{} {}: {} = ...;", S(kw), S(d.name), copy d.ty));
    }
}

// after the name of a val or var: another language's type or value (val a[3]: i32, val int x)
attach fn foreign_let(this: parser&, name: str, at: span, mutable: bool) -> compile_error!void {
    if (this.is(":") || this.is("=") || this.is(";") || this.on_new_line()) {
        return;
    }
    val kw = if (mutable) "var" else "val";
    if (this.is_ident()) {
        val t = foreign_type(name) ?? name;
        return with_help(fails(at.to(this.span()), "the name comes first, then a ':' and its type"), fmt3("{} {}: {} = ...;", S(kw), S(ident_of(this.tok()) ?? "x"), S(t)));
    }
    if (this.is("[")) {
        return with_help(this.unexpected("':' or '='"), fmt2("an array's size is part of its type: {} {}: i32[3] = { 1, 2, 3 };", S(kw), S(name)));
    }
    if (this.is(",")) {
        return with_help(this.unexpected("':' or '='"), fmt2("one {} declares one name ({} (a, b) = pair; takes a tuple apart)", S(kw), S(kw)));
    }
    if (this.is_literal()) {
        return this.unexpected("':' or '='");
    }
}

// `if x == 1 {`, `for i in xs {`: kw, just read, isn't followed by its '('
attach fn foreign_head(this: parser&, kw: str) -> compile_error {
    val what = fmt("'(' after {}", S(kw));
    var how = S("for (x) in xs { ... }, or for (i) in 0..10 { ... }");
    if (kw != "for") {
        how = fmt("{} (...) { ... }", S(kw));
    }
    return with_help(this.expected_found(what.as_str()), move how);
}

// what for's parentheses hold in other languages: for (int i = 0; ...), for (x in xs), for (0..10) |i|
attach fn foreign_for(this: parser&) -> compile_error!void {
    val sp = this.span();
    var k: usize = 0;
    while (this.is_ident_at(k) || this.is_kw_at(k, "var") || this.is_kw_at(k, "val")) {
        k += 1;
    }
    if (this.is(";") || (k > 0 && (this.is_at(k, "=") || this.is_at(k, ";")))) {
        return with_help(fails(sp, "for goes over a range or a collection"), S("for (i) in 0..10 { ... }; with any other step, while (i < 10) { ... i += 2; }"));
    }
    // (JavaScript's `of` is one more name)
    val more = k > 1 && this.is_at(k, ")");
    val names = k > 0 && (this.is_kw_at(k, "in") || this.is_at(k, ":"));
    if (more || names || (k == 0 && !this.is(")") && this.is_at(this.group_end(0) + 1, "|"))) {
        return with_help(fails(sp, "for's parentheses hold only the name for each value"), S("for (x) in xs { ... }, or for (x, i) in xs { ... } with its index"));
    }
}

// a literal's entry that assigns: { x = 1 } and { .x = 1 }
attach fn foreign_entry(this: parser&, value: expr&) -> compile_error!void {
    match (value.kind) {
        .ASSIGN(op, to, x) => {
            if (op == null) {
                val name = this.source_of(to.span);
                val bare = if (name.len > 0 && name[0] == '.') name[1..] else name;
                return with_help(fails(value.span, "a literal's field is set with ':', not '='"), fmt("{}: ...", S(bare)));
            }
        },
        default => {},
    }
}

// ---------- items ----------

// where an item had to start: what another language's declaration is in Volt, or that a statement
// can't be here
attach fn foreign_item(this: parser&) -> compile_error {
    val sp = this.span();
    val w = ident_of(this.tok()) ?? "";
    if (this.is("}")) {
        return with_help(fails(sp, "this '}' closes nothing"), S("every '{' above is closed already: there may be a '}' too many"));
    }
    if (this.is(";") && this.before(1) == "}") {
        return with_help(fails(sp, "a declaration ends at its '}'"), S("take this ';' out"));
    }
    if (this.is(":") && one_of(this.word_before(1), "public internal")) {
        return with_help(fails(sp, "there's no ':' here"), fmt("{} goes in front of each declaration it's for", S(this.word_before(1))));
    }
    val base = this.expected_found("an item (fn, struct, enum, error, trait, type, attach, namespace, use, var, val)");
    if (w == "") {
        match (*this.tok()) {
            .BUILTIN(b) => { return with_help(base, S(ATTRIBUTES_HELP)); },
            .STR(s) => {
                if (this.word_before(1) == "export") {
                    return with_help(base, S("what's exported is C's already: export fn f() -> void { ... }"));
                }
                return base;
            },
            default => {},
        }
        if (this.is("{") && this.word_before(2) == "extern") {
            return with_help(base, S("each fn says it: extern \"C\" fn puts(s: cstr) -> i32;"));
        }
        return base;
    }
    var help = "";
    if (one_of(w, "import include require from")) {
        help = "a namespace is used with use std::io;, a C header with use { \"stdio.h\" } as c;";
    } else if (one_of(w, "fun func function def proc")) {
        help = "a function is fn main() -> void { ... }";
    } else if (one_of(w, "pub private protected global")) {
        help = "a declaration has public or internal in front, or neither: public fn f() -> void { ... }";
    } else if (one_of(w, "class record object data")) {
        help = "a struct holds the fields, and its methods go outside it: struct rect { w: f64; } attach fn area(this: rect&) -> f64 { ... }";
    } else if (w == "impl") {
        help = "a method is attach fn area(this: rect&) -> f64 { ... }, and a trait's go in attach shape -> rect { ... }";
    } else if (one_of(w, "interface protocol concept")) {
        help = "Volt has traits: trait shape { ... }";
    } else if (w == "typedef" || w == "using") {
        help = "another name for a type is type id = u32;";
    } else if (w == "union") {
        help = "an enum's variants can hold values: enum shape { CIRCLE: f64, POINT }";
    } else if (w == "template") {
        help = "generic parameters go in front: <T: type> fn max(a: T, b: T) -> T { ... }";
    } else if (one_of(w, "mod module package")) {
        help = "names are grouped in a namespace: namespace geo { ... }";
    } else if (w == "type" && this.is_ident_at(1)) {
        help = "another name for a type is type id = u32;";
    } else if (w == "test") {
        help = "a test's name is a string: test \"adds\" { ... }";
    } else if (w == "const" && this.is_kw_at(1, "fn")) {
        help = "a fn that runs at compile time is a comptime fn";
    } else if (one_of(w, "inline __inline") && ident_of(this.tok_at(1)) != null) {
        help = "it's an attribute: @attributes([@inline]) fn f() -> void { ... }";
    } else if (w == "static" && this.is_kw_at(1, "fn")) {
        help = "a fn is static only in its receiver (static this); one its package keeps to itself is internal fn";
    }
    if (help != "") {
        return with_help(base, S(help));
    }
    if (!is_keyword(w) || w == "static") {
        this.foreign_decl() catch |e| { return e; };
        val d = this.as_c_decl();
        if (d) {
            if (this.is_at(d.len, "(")) {
                // int main() {
                return with_help(fails(sp, "a function starts with fn, and its return type goes after ->"), fmt2("fn {}() -> {} { ... }", S(d.name), copy d.ty));
            }
        }
    }
    val after = if (!is_keyword(w) && this.is_at(1, "(")) this.group_end(2) + 1 else 0;
    if (after > 0 && (this.is_at(after, "->") || this.is_at(after, "{"))) {
        return with_help(fails(sp, "a function starts with fn"), fmt("fn {}() -> void { ... }", S(w)));
    }
    val called = !is_keyword(w) && (this.is_at(1, "(") || this.is_at(1, "::") || this.is_at(1, ".") || this.is_at(1, "="));
    if (called || one_of(w, "if for while loop match return break continue defer")) {
        return with_help(fails(sp, "a statement goes in a function, and this one is outside"), S("a program starts at fn main() -> void { ... }; if this is meant to be in one, a '}' above closes it too early"));
    }
    val words: str[] = { "fn", "struct", "enum", "error", "trait", "type", "attach", "namespace", "use", "var", "val", "static", "internal", "public", "async", "comptime", "export", "extern" };
    var cands: std::vec<str> = {};
    for (k) in words {
        put(&cands, k);
    }
    val c = closest(w, &cands) ?? return base;
    return with_help(base, fmt("did you mean '{}'?", S(c)));
}

// after an enum's variant: Rust's A(i32) and A { x: i32 }
attach fn foreign_payload(this: parser&) -> compile_error!void {
    if (this.is("(") || this.is("{")) {
        return with_help(this.expected_found("',' or '}'"), S("what a variant holds goes after a ':', as a type: CIRCLE: f64; several values are a tuple, (f64, str), or a struct"));
    }
}

// generic parameters after the name (fn max<T: type>(...)): they go in front of the declaration.
// what says which it is
attach fn foreign_generics(this: parser&, what: str) -> compile_error!void {
    if (this.is_ident_at(1) && this.is_at(2, ":")) {
        val t = ident_of(this.tok_at(1)) ?? "T";
        return with_help(fail(this.span(), fmt("generic parameters go in front of the {}", S(what))), fmt3("<{}: type> {} {}...", S(t), S(what), S(this.word_before(1))));
    }
}

// a struct's member (its '{' is open) that isn't `name: type`: a method, or C's `int x;`
attach fn foreign_field(this: parser&, open: span) -> compile_error!void {
    val sp = this.span();
    // an item starts with attributes, public or internal too: past those a field is `name:`
    var at: usize = 0;
    if (this.is_builtin("attributes") && this.is_at(1, "(")) {
        at = this.group_end(2) + 1;
    }
    if (this.is_kw_at(at, "public") || this.is_kw_at(at, "internal")) {
        at += 1;
    }
    if (!this.is_at(at + 1, ":")) {
        val e = this.unclosed(open);
        if (e) {
            return copy e;
        }
    }
    if (this.is_kw("fn") || (this.is_kw_at(1, "fn") && one_of(ident_of(this.tok()) ?? "", "static attach pub public internal"))) {
        return with_help(fails(sp, "a struct holds only its fields"), S("a method goes outside it: attach fn area(this: rect&) -> f64 { ... }"));
    }
    if (one_of(ident_of(this.tok()) ?? "", "val var let const pub private") && this.is_ident_at(1)) {
        return with_help(fails(sp, "a field is its name, a ':' and its type"), fmt("{}: i32;", S(ident_of(this.tok_at(1)) ?? "x")));
    }
    val d = this.as_c_decl() ?? return;
    if (!this.is_at(d.len, ":")) {
        return with_help(fails(this.span_of(d.len), "a field is its name, a ':' and its type"), fmt2("{}: {};", S(d.name), copy d.ty));
    }
}

// a parameter that isn't `name: type`: C's `int x`, Rust's `&self`, Python's `self`
attach fn foreign_param(this: parser&) -> compile_error!void {
    val n: usize = if (this.is("&")) 1 else 0;
    val self_ = this.is_kw_at(n, "self") && !this.is_at(n + 1, ":");
    if (self_ || (n == 1 && (this.is_kw_at(1, "mut") || this.is_kw_at(1, "this")))) {
        return with_help(fails(this.span(), "a method's receiver is this, with its type"), S("attach fn area(this: rect&) -> f64 { ... }"));
    }
    val d = this.as_c_decl() ?? return;
    return with_help(fails(this.span_of(d.len), "a parameter is its name, a ':' and its type"), fmt2("{}: {}", S(d.name), copy d.ty));
}

// a fn's parameters (and, with typed, its return type) aren't followed by its body: a return type
// without its ->, or a declaration without its ;
attach fn foreign_ret(this: parser&, typed: bool) -> compile_error!void {
    if (!typed && !this.on_new_line() && (this.is(":") || this.is("!") || this.is_ident())) {
        var t = ident_of(this.tok()) ?? ident_of(this.tok_at(1)) ?? "i32";
        t = foreign_type(t) ?? t;
        return with_help(this.expected_found("'->' or '{'"), fmt("a return type has an arrow in front: -> {}", S(t)));
    }
    val e = this.missing_at_line_end("'{' (or ';', for a fn without a body)") ?? return;
    return e;
}
