// Libraries written in other languages that a package uses ([foreign]): bolt builds each into a
// static library and writes a C header of its C API, which Volt code imports like any C header
// (`use { "NAME.h" } as NAME;`). The header comes from the source: for Rust, the
// #[no_mangle] extern "C" fns and the #[repr(C)] structs and enums; for Zig, the export fns and the
// extern structs and enums. What a header can't say is left out, with a comment.
use std::collections::BTreeSet;
use std::path::Path;

// ---------- tokens ----------

#[derive(Debug, Clone, PartialEq)]
pub(crate) enum Tok {
    Id(String),
    Num(String),
    Str(String),
    P(String), // punctuation: one char, or ::, ->
}

/// Rust or Zig source as tokens (comments, char literals and lifetimes dropped). << and >> are
/// tokens where they shift by a number; elsewhere each < and > can be a type's
pub(crate) fn lex(src: &str) -> Vec<Tok> {
    let b = src.as_bytes();
    let mut out = Vec::new();
    let mut i = 0;
    while i < b.len() {
        let c = b[i];
        if c.is_ascii_whitespace() {
            i += 1;
        } else if b[i..].starts_with(b"//") {
            while i < b.len() && b[i] != b'\n' {
                i += 1;
            }
        } else if b[i..].starts_with(b"/*") {
            let mut depth = 0;
            while i < b.len() {
                if b[i..].starts_with(b"/*") {
                    depth += 1;
                    i += 2;
                } else if b[i..].starts_with(b"*/") {
                    depth -= 1;
                    i += 2;
                    if depth == 0 {
                        break;
                    }
                } else {
                    i += 1;
                }
            }
        } else if b[i..].starts_with(b"\\\\") {
            // a line of a Zig multi-line string: the rest of it is text
            while i < b.len() && b[i] != b'\n' {
                i += 1;
            }
        } else if let Some((text, end)) = raw_string(src, i) {
            out.push(Tok::Str(text.to_string()));
            i = end;
        } else if c == b'"' {
            let s = i + 1;
            i += 1;
            while i < b.len() && b[i] != b'"' {
                i += if b[i] == b'\\' { 2 } else { 1 };
            }
            out.push(Tok::Str(src[s..i.min(b.len())].to_string()));
            i += 1;
        } else if c == b'\'' {
            // a char literal ('a', 'é', '\n') or a lifetime ('a): neither matters here
            let one = src[i + 1..].chars().next().map_or(1, char::len_utf8);
            if b.get(i + 1) == Some(&b'\\') || b.get(i + 1 + one) == Some(&b'\'') {
                // (past what a \ escapes: '\'' and '\\' too)
                i += if b.get(i + 1) == Some(&b'\\') { 3 } else { 2 };
                while i < b.len() && b[i] != b'\'' {
                    i += 1;
                }
                i += 1;
            } else {
                i += 1;
                while i < b.len() && (b[i].is_ascii_alphanumeric() || b[i] == b'_') {
                    i += 1;
                }
            }
        } else if b[i..].starts_with(b"@\"") {
            // Zig's @"a name": whole, as it's written (@"error" isn't the keyword)
            let s = i;
            i += 2;
            while i < b.len() && b[i] != b'"' {
                i += if b[i] == b'\\' { 2 } else { 1 };
            }
            i = (i + 1).min(b.len());
            out.push(Tok::Id(src[s..i].to_string()));
        } else if c == b'`' {
            // Kotlin's and Swift's `a name`: whole too
            let s = i;
            i += 1;
            while i < b.len() && b[i] != b'`' && b[i] != b'\n' {
                i += 1;
            }
            i = (i + 1).min(b.len());
            out.push(Tok::Id(src[s..i].to_string()));
        } else if c.is_ascii_alphabetic() || c == b'_' || c == b'@' || c >= 0x80 {
            // a name; one in letters past ASCII (π, naïve, a byte order mark) whole
            let s = i;
            i += 1;
            while i < b.len() && (b[i].is_ascii_alphanumeric() || b[i] == b'_' || b[i] >= 0x80) {
                i += 1;
            }
            out.push(Tok::Id(src[s..i].to_string()));
        } else if c.is_ascii_digit() {
            let s = i;
            while i < b.len() && (b[i].is_ascii_alphanumeric() || b[i] == b'_') {
                i += 1;
            }
            out.push(Tok::Num(src[s..i].replace('_', "")));
        } else if b[i..].starts_with(b"::") || b[i..].starts_with(b"->") {
            out.push(Tok::P(src[i..i + 2].to_string()));
            i += 2;
        } else if (b[i..].starts_with(b"<<") || b[i..].starts_with(b">>")) && src[i + 2..].trim_start().starts_with(|c: char| c.is_ascii_digit()) {
            out.push(Tok::P(src[i..i + 2].to_string()));
            i += 2;
        } else {
            out.push(Tok::P((c as char).to_string()));
            i += 1;
        }
    }
    out
}

/// a Rust raw string starting at byte i (r"C:\", br#"a "quoted" word"#): its text and where it ends
fn raw_string(src: &str, i: usize) -> Option<(&str, usize)> {
    let after = ["r", "br", "cr"].iter().find_map(|p| src.get(i..)?.strip_prefix(p).filter(|t| t.starts_with(['"', '#'])))?;
    let text = after.trim_start_matches('#');
    let close = format!("\"{}", "#".repeat(after.len() - text.len()));
    // (r#type is a name)
    let text = text.strip_prefix('"')?;
    let n = text.find(&close).unwrap_or(text.len());
    Some((&text[..n], (src.len() - text.len() + n + close.len()).min(src.len())))
}

/// a cursor over tokens
pub(crate) struct Cur<'a> {
    pub(crate) t: &'a [Tok],
    pub(crate) i: usize,
}

impl<'a> Cur<'a> {
    pub(crate) fn peek(&self) -> Option<&Tok> {
        self.t.get(self.i)
    }
    pub(crate) fn is(&self, p: &str) -> bool {
        matches!(self.peek(), Some(Tok::P(q)) if q == p)
    }
    pub(crate) fn is_id(&self, w: &str) -> bool {
        matches!(self.peek(), Some(Tok::Id(q)) if q == w)
    }
    pub(crate) fn eat(&mut self, p: &str) -> bool {
        let y = self.is(p) || self.is_id(p);
        if y {
            self.i += 1;
        }
        y
    }
    pub(crate) fn id(&mut self) -> Option<String> {
        match self.peek() {
            Some(Tok::Id(s)) => {
                let s = s.clone();
                self.i += 1;
                Some(s)
            }
            _ => None,
        }
    }
    /// past a group that starts at the current token ((, [, {), nested ones included
    pub(crate) fn skip_group(&mut self) {
        let open = match self.peek() {
            Some(Tok::P(p)) => p.clone(),
            _ => return,
        };
        let close = match open.as_str() {
            "(" => ")",
            "[" => "]",
            "{" => "}",
            "<" => ">",
            _ => return,
        };
        let mut depth = 0;
        while let Some(t) = self.peek() {
            if let Tok::P(p) = t {
                if *p == open {
                    depth += 1;
                } else if p == close {
                    depth -= 1;
                    if depth == 0 {
                        self.i += 1;
                        return;
                    }
                } else if open == "<" && p == "-" && matches!(self.t.get(self.i + 1), Some(Tok::P(q)) if q == ">") {
                    self.i += 1; // the > of -> in fn(A) -> B isn't a closing one
                }
            }
            self.i += 1;
        }
    }
    /// past the group that starts at the current token: what's inside it (nothing when there's no
    /// group here, and all there is when the file ends before it does)
    fn group(&mut self) -> &'a [Tok] {
        let start = self.i;
        self.skip_group();
        self.t.get(start + 1..self.i.saturating_sub(1)).unwrap_or_default()
    }
    /// the tokens of a group's inside, split at its top-level commas
    pub(crate) fn group_items(&mut self) -> Vec<Vec<Tok>> {
        let mut c = Cur { t: self.group(), i: 0 };
        let mut out = Vec::new();
        let mut cur = Vec::new();
        // of the <s; a nested group goes in whole, as a < in some code there compares
        let mut depth = 0;
        while c.i < c.t.len() {
            let start = c.i;
            c.i += 1;
            if let Tok::P(p) = &c.t[start] {
                match p.as_str() {
                    "(" | "[" | "{" => {
                        c.i = start;
                        c.skip_group();
                    }
                    "<" => depth += 1,
                    ">" if start == 0 || c.t[start - 1] != Tok::P("-".into()) => depth -= 1,
                    "," if depth == 0 => {
                        out.push(std::mem::take(&mut cur));
                        continue;
                    }
                    _ => {}
                }
            }
            cur.extend_from_slice(&c.t[start..c.i]);
        }
        if !cur.is_empty() {
            out.push(cur);
        }
        out
    }
}

// ---------- the header ----------

/// a C API read from source: declarations in order, and what was left out
#[derive(Default)]
struct Api {
    enums: Vec<(String, String, Vec<(String, i128)>, String)>, // name, C tag type, (variant, value), the constants' prefix
    aliases: Vec<(String, String)>,                    // a transparent type: name, its field's C type
    typedefs: Vec<String>,                             // typedef struct N N; and the like, in order
    bodies: Vec<Body>,                                 // their definitions, in source order
    fns: Vec<String>,                                  // C prototypes
    left_out: Vec<String>,
    known: BTreeSet<String>, // struct, union and enum names, which C types can name
}

/// the definition of a struct or union, and the C types of what it holds
struct Body {
    name: String,
    holds: Vec<String>,
    text: String,
}

/// items (by their name, and the C types each needs whole) in an order C takes: what one needs before
/// it, else as they came
fn needed_first<T>(items: &[T], of: impl Fn(&T) -> (&str, Vec<&str>)) -> Vec<&T> {
    let mut out: Vec<&T> = Vec::new();
    let mut left: Vec<&T> = items.iter().collect();
    while !left.is_empty() {
        let waits = |x: &T| of(x).1.iter().any(|t| left.iter().any(|y| of(y).0 == t.split('[').next().unwrap_or_default().trim_end()));
        // (types that hold each other are no program: whatever's first)
        let k = left.iter().position(|x| !waits(x)).unwrap_or(0);
        out.push(left.remove(k));
    }
    out
}

/// fields as C declares them, each on its own line at this indent
fn fields_text(fs: &[(String, String)], indent: &str) -> String {
    fs.iter().map(|(f, t)| format!("{indent}{};\n", declare(t, f))).collect()
}

impl Api {
    fn header(&self, name: &str, what: &str) -> String {
        let guard = format!("VOLT_FOREIGN_{}_H", name.to_uppercase());
        let mut out = format!("// {name}: the C API of {what}, written by bolt from its source\n#ifndef {guard}\n#define {guard}\n#include <stdbool.h>\n#include <stddef.h>\n#include <stdint.h>\n");
        for (n, tag, vs, pre) in &self.enums {
            out.push_str(&format!("\ntypedef {tag} {n};\nenum {{\n"));
            for (v, x) in vs {
                out.push_str(&format!("    {pre}_{v} = {x},\n"));
            }
            out.push_str("};\n");
        }
        for t in &self.typedefs {
            out.push('\n');
            out.push_str(t);
        }
        if !self.typedefs.is_empty() {
            out.push('\n');
        }
        for (n, t) in needed_first(&self.aliases, |(n, t)| (n, vec![t])) {
            out.push_str(&format!("\ntypedef {};\n", declare(t, n)));
        }
        for b in needed_first(&self.bodies, |b| (&b.name, b.holds.iter().map(String::as_str).collect())) {
            out.push('\n');
            out.push_str(&b.text);
        }
        if !self.fns.is_empty() {
            out.push('\n');
        }
        for f in &self.fns {
            out.push_str(f);
            out.push_str(";\n");
        }
        for l in &self.left_out {
            out.push_str(&format!("// left out: {l}\n"));
        }
        out.push_str(&format!("\n#endif // {guard}\n"));
        out
    }
}

/// a C declaration of name with type t ("int32_t x", "int32_t (*f)(int32_t)", "char buf[4]")
fn declare(t: &str, name: &str) -> String {
    // (a parameter or field can have a name that's C's own word)
    const WORDS: [&str; 36] = [
        "auto", "bool", "break", "case", "char", "const", "continue", "default", "do", "double", "else", "enum", "extern", "float", "for", "goto", "if", "inline", "int", "long", "register", "restrict", "return", "short", "signed",
        "sizeof", "static", "struct", "switch", "typedef", "union", "unsigned", "void", "volatile", "while", "asm",
    ];
    let name = &if WORDS.contains(&name) { format!("{name}_") } else { name.to_string() };
    if let Some(at) = t.find("(*)") {
        return format!("{}(*{name}){}", &t[..at], &t[at + 3..]);
    }
    if let Some(at) = t.find('[') {
        return format!("{} {name}{}", &t[..at].trim_end(), &t[at..]);
    }
    if t.ends_with('*') {
        format!("{t}{name}")
    } else {
        format!("{t} {name}")
    }
}

fn prim(name: &str) -> Option<&'static str> {
    Some(match name {
        "i8" => "int8_t",
        "i16" => "int16_t",
        "i32" => "int32_t",
        "i64" => "int64_t",
        "u8" => "uint8_t",
        "u16" => "uint16_t",
        "u32" => "uint32_t",
        "u64" => "uint64_t",
        "isize" => "intptr_t",
        "usize" => "size_t",
        "f32" => "float",
        "f64" => "double",
        "bool" => "bool",
        "c_char" => "char",
        "c_schar" => "signed char",
        "c_uchar" => "unsigned char",
        "c_short" => "short",
        "c_ushort" => "unsigned short",
        "c_int" => "int",
        "c_uint" => "unsigned int",
        "c_long" => "long",
        "c_ulong" => "unsigned long",
        "c_longlong" => "long long",
        "c_ulonglong" => "unsigned long long",
        "c_float" => "float",
        "c_double" => "double",
        "c_void" | "anyopaque" => "void",
        _ => return None,
    })
}

/// "T *" for a pointer to C type t (const when it is), keeping function pointers and pointers apart
fn pointer_to(t: &str, constant: bool) -> String {
    let c = if constant && !t.ends_with('*') { "const " } else { "" };
    if t.ends_with('*') {
        format!("{t}*")
    } else {
        format!("{c}{t} *")
    }
}

// ---------- Rust ----------

/// the C type of a Rust type (its tokens), or None
fn rust_ty(api: &Api, t: &[Tok]) -> Option<String> {
    let mut c = Cur { t, i: 0 };
    let ty = rust_ty_at(api, &mut c)?;
    (c.i == t.len()).then_some(ty)
}

fn rust_ty_at(api: &Api, c: &mut Cur) -> Option<String> {
    // paths like std::os::raw::c_int, core::ffi::c_char: the last segment counts
    if c.eat("*") {
        let constant = c.eat("const");
        if !constant {
            c.eat("mut");
        }
        let inner = rust_ty_at(api, c)?;
        return Some(pointer_to(&inner, constant));
    }
    if c.eat("&") {
        let constant = !c.eat("mut");
        let inner = rust_ty_at(api, c)?;
        return Some(pointer_to(&inner, constant));
    }
    if c.is("(") {
        let items = c.group_items();
        return items.is_empty().then(|| "void".to_string());
    }
    if c.eat("extern") || c.eat("unsafe") {
        c.eat("extern");
        if let Some(Tok::Str(_)) = c.peek() {
            c.i += 1;
        }
        return rust_fn_ptr(api, c);
    }
    if c.is_id("fn") {
        return None; // a Rust fn pointer isn't a C one
    }
    let mut name = c.id()?;
    while c.eat("::") {
        name = c.id()?;
    }
    if name == "Option" && c.is("<") {
        // Option<&T>, Option<extern "C" fn>: a nullable pointer
        let args = c.group_items();
        if args.len() != 1 {
            return None;
        }
        let first = args[0].first();
        if !matches!(first, Some(Tok::P(p)) if p == "&") && !matches!(first, Some(Tok::Id(w)) if w == "extern" || w == "unsafe" || w == "NonNull") {
            return None;
        }
        return rust_ty(api, &args[0]);
    }
    if name == "NonNull" && c.is("<") {
        let args = c.group_items();
        let inner = rust_ty(api, args.first()?)?;
        return Some(pointer_to(&inner, false));
    }
    if let Some(p) = prim(&name) {
        return Some(p.to_string());
    }
    api.known.contains(&name).then_some(name)
}

/// a field's type: rust_ty's, and an array [T; N] (int32_t[3][2] for [[i32; 2]; 3])
fn rust_field_ty(api: &Api, t: &[Tok]) -> Option<String> {
    if !matches!(t.first(), Some(Tok::P(p)) if p == "[") || !matches!(t.last(), Some(Tok::P(p)) if p == "]") {
        return rust_ty(api, t);
    }
    let mut depth = 0;
    let mut semi = None;
    for (i, x) in t.iter().enumerate().take(t.len() - 1).skip(1) {
        match x {
            Tok::P(p) if p == "[" || p == "(" || p == "<" => depth += 1,
            Tok::P(p) if p == "]" || p == ")" || p == ">" => depth -= 1,
            Tok::P(p) if p == ";" && depth == 0 => {
                semi = Some(i);
                break;
            }
            _ => {}
        }
    }
    let semi = semi?;
    let n = int_value(&t[semi + 1..t.len() - 1])?;
    let inner = rust_field_ty(api, &t[1..semi])?;
    let at = inner.find('[').unwrap_or(inner.len());
    Some(format!("{}[{n}]{}", &inner[..at], &inner[at..]))
}

/// a field, variant or parameter without the #[...]s before it
fn bare(item: &[Tok]) -> &[Tok] {
    let mut c = Cur { t: item, i: 0 };
    while c.eat("#") {
        c.skip_group();
    }
    &item[c.i..]
}

/// a struct's, union's or variant's fields from its braces or parentheses (a tuple's are _0, _1..),
/// or why one can't be declared
fn rust_fields(api: &Api, group: &[Vec<Tok>], tuple: bool) -> Result<Vec<(String, String)>, String> {
    let mut fields = Vec::new();
    for f in group {
        let f = bare(f);
        let (fname, ty) = if tuple {
            // (pub T, pub(crate) U)
            let mut k = 0;
            if matches!(f.first(), Some(Tok::Id(w)) if w == "pub") {
                k = 1;
                if matches!(f.get(1), Some(Tok::P(p)) if p == "(") {
                    k = f.iter().position(|t| *t == Tok::P(")".into())).map_or(1, |e| e + 1);
                }
            }
            (format!("_{}", fields.len()), f[k..].to_vec())
        } else {
            let Some(colon) = f.iter().position(|t| *t == Tok::P(":".into())) else { continue };
            let Some(Tok::Id(fname)) = f[..colon].last() else { continue };
            (fname.clone(), f[colon + 1..].to_vec())
        };
        match rust_field_ty(api, &ty) {
            Some(t) => fields.push((fname, t)),
            None => return Err(format!("field {fname}'s type")),
        }
    }
    Ok(fields)
}

/// extern "C" fn(A, B) -> R, after the extern "C": a C function pointer type, "R (*)(A, B)"
fn rust_fn_ptr(api: &Api, c: &mut Cur) -> Option<String> {
    if !c.eat("fn") || !c.is("(") {
        return None;
    }
    let params = c.group_items();
    let mut ps = Vec::new();
    for p in &params {
        // an argument may be named (x: i32)
        let ty = match p.iter().position(|t| *t == Tok::P(":".into())) {
            Some(k) if k == 1 => &p[2..],
            _ => &p[..],
        };
        ps.push(rust_ty(api, ty)?);
    }
    let ret = if c.eat("->") { rust_ty_at(api, c)? } else { "void".into() };
    let ps = if ps.is_empty() { "void".to_string() } else { ps.join(", ") };
    Some(format!("{ret} (*)({ps})"))
}

/// the C API of a Rust crate's sources (each file's text)
fn rust_api(files: &[String]) -> Api {
    let mut api = Api::default();
    let toks: Vec<Vec<Tok>> = files.iter().map(|f| lex(f)).collect();
    // the names first: a fn may use a struct declared after it
    for t in &toks {
        for_items(t, &mut |attrs, item| {
            if (repr(attrs, "C") || repr_int(attrs).is_some() || repr(attrs, "transparent")) && item.len() > 2 {
                if let Some(n) = item_name(item, &["struct", "enum", "union"]) {
                    api.known.insert(n);
                }
            }
        });
    }
    settled(api.known, |api| {
        for t in &toks {
            for_items(t, &mut |attrs, item| rust_item(api, attrs, item));
        }
    })
}

/// the API `read` finds when these types can be named. One it has to leave out isn't there for what
/// was read before it either: read again without it
fn settled(mut known: BTreeSet<String>, mut read: impl FnMut(&mut Api)) -> Api {
    loop {
        let mut api = Api { known: known.clone(), ..Api::default() };
        read(&mut api);
        if api.known == known {
            return api;
        }
        known = api.known;
    }
}

/// calls f with each top-level item's attributes (the tokens of each #[...]) and its tokens
fn for_items(t: &[Tok], f: &mut dyn FnMut(&[Vec<Tok>], &[Tok])) {
    let mut c = Cur { t, i: 0 };
    let mut attrs = Vec::new();
    while c.i < t.len() {
        if c.is("#") {
            c.i += 1;
            c.eat("!");
            if c.is("[") {
                attrs.push(c.group().to_vec());
            }
            continue;
        }
        // an item: up to its ; or its body, a mod's body being items of its own
        let start = c.i;
        let mut is_mod = false;
        while c.i < t.len() {
            if c.is_id("mod") {
                is_mod = true;
            }
            if c.is(";") {
                c.i += 1;
                break;
            }
            if c.is("{") {
                if is_mod {
                    for_items(c.group(), f);
                } else {
                    c.skip_group();
                    // a struct body ends the item; so does a fn's
                }
                break;
            }
            if c.is("(") || c.is("[") {
                c.skip_group();
                continue;
            }
            c.i += 1;
        }
        if !is_mod {
            f(&attrs, &t[start..c.i]);
        }
        attrs.clear();
    }
}

/// what's in the #[repr(...)]s: C, u8, packed, align(8)
fn reprs(attrs: &[Vec<Tok>]) -> Vec<String> {
    let lists = attrs.iter().filter(|a| a.first() == Some(&Tok::Id("repr".into())));
    lists.flat_map(|a| Cur { t: a, i: 1 }.group_items()).map(|r| r.iter().map(tok_text).collect()).collect()
}

fn repr(attrs: &[Vec<Tok>], what: &str) -> bool {
    reprs(attrs).iter().any(|r| r == what)
}

/// #[repr(u8)] and the like: the C tag type
fn repr_int(attrs: &[Vec<Tok>]) -> Option<&'static str> {
    reprs(attrs).iter().filter(|r| r.starts_with(['i', 'u'])).find_map(|r| prim(r))
}

/// the C name of a fn other languages can call: #[no_mangle]'s is its own, #[export_name = "x"]'s is x
/// (either in unsafe(...)); None when it has neither
fn exported_name(attrs: &[Vec<Tok>], name: &str) -> Option<String> {
    attrs.iter().find_map(|a| {
        let inner = Cur { t: a, i: 1 }.group_items();
        match if a.first() == Some(&Tok::Id("unsafe".into())) { inner.first()?.as_slice() } else { a } {
            [Tok::Id(w)] if w == "no_mangle" => Some(name.to_string()),
            [Tok::Id(w), Tok::P(eq), Tok::Str(s)] if w == "export_name" && eq == "=" => Some(s.clone()),
            _ => None,
        }
    })
}

/// tokens back as one line of source: `pub fn area(w: f64) -> f64`, `fn get(self: *Self) u32`
pub(crate) fn toks_line(t: &[Tok]) -> String {
    let mut out = String::new();
    let mut prev = String::new();
    for x in t {
        let s = tok_text(x);
        let glue_left = matches!(s.as_str(), "," | ")" | "]" | ":" | ";" | "." | "?" | ">" | "::" | "(" | "<" | "!") && prev != "->";
        let glue_right = matches!(prev.as_str(), "(" | "[" | "&" | "*" | "." | "::" | "<" | "!" | "@") || (prev == "]" && out.ends_with("[]"));
        if !out.is_empty() && !glue_left && !glue_right {
            out.push(' ');
        }
        out.push_str(&s);
        prev = s;
    }
    out
}

pub(crate) fn tok_text(t: &Tok) -> String {
    match t {
        Tok::Id(s) | Tok::Num(s) | Tok::P(s) => s.clone(),
        Tok::Str(s) => format!("\"{s}\""),
    }
}

/// the name after the first of `kinds` (struct Foo, fn bar)
fn item_name(item: &[Tok], kinds: &[&str]) -> Option<String> {
    let k = item.iter().position(|t| matches!(t, Tok::Id(w) if kinds.contains(&w.as_str())))?;
    match item.get(k + 1) {
        Some(Tok::Id(n)) => Some(n.clone()),
        _ => None,
    }
}

fn rust_item(api: &mut Api, attrs: &[Vec<Tok>], item: &[Tok]) {
    let is_pub = matches!(item.first(), Some(Tok::Id(w)) if w == "pub");
    let words: Vec<&str> = item.iter().take_while(|t| !matches!(t, Tok::P(p) if p == "(" || p == "{" || p == "<")).filter_map(|t| if let Tok::Id(w) = t { Some(w.as_str()) } else { None }).collect();
    if words.contains(&"fn") {
        // (extern with no "C" is that too)
        let before = &item[..item.iter().position(|t| *t == Tok::Id("fn".into())).unwrap_or(0)];
        let extern_c = before.iter().position(|t| *t == Tok::Id("extern".into())).is_some_and(|k| match before.get(k + 1) {
            Some(Tok::Str(s)) => s == "C" || s == "C-unwind",
            _ => true,
        });
        let Some(name) = item_name(item, &["fn"]).and_then(|n| exported_name(attrs, &n)).filter(|_| extern_c) else { return };
        let mut c = Cur { t: item, i: 0 };
        while c.i < item.len() && !c.is("(") {
            c.i += 1;
        }
        let params = c.group_items();
        let mut ps = Vec::new();
        for p in params.iter().map(|p| bare(p)) {
            let Some(colon) = p.iter().position(|t| *t == Tok::P(":".into())) else { continue };
            let pname = match p[..colon].last() {
                Some(Tok::Id(n)) if n != "_" => n.clone(),
                _ => format!("a{}", ps.len()),
            };
            match rust_ty(api, &p[colon + 1..]) {
                Some(t) => ps.push(declare(&t, &pname)),
                None => {
                    api.left_out.push(format!("fn {name} (parameter {pname}'s type)"));
                    return;
                }
            }
        }
        let ret = if c.eat("->") {
            let s = c.i;
            while c.i < item.len() && !c.is("{") && !c.is(";") && !c.is_id("where") {
                c.i += 1;
            }
            match rust_ty(api, &item[s..c.i]) {
                Some(t) if t != "!" => t,
                _ => {
                    api.left_out.push(format!("fn {name} (its return type)"));
                    return;
                }
            }
        } else {
            "void".into()
        };
        let ps = if ps.is_empty() { "void".to_string() } else { ps.join(", ") };
        api.fns.push(format!("{}({ps})", declare(&ret, &name)));
    } else if (words.contains(&"struct") || words.contains(&"union")) && is_pub && (repr(attrs, "C") || repr(attrs, "transparent")) {
        let union = words.contains(&"union");
        let Some(name) = item_name(item, &["struct", "union"]) else { return };
        let kind = if union { "union" } else { "struct" };
        // its fields from its braces, or a tuple struct's parentheses; a unit struct has none:
        // incomplete (C has no empty struct), which a pointer to it takes
        let after = item.iter().position(|t| matches!(t, Tok::Id(w) if *w == name)).map_or(0, |k| k + 1);
        let open = item[after..].iter().position(|t| *t == Tok::P("{".into()) || *t == Tok::P("(".into())).map(|k| k + after);
        let Some(open) = open else {
            api.typedefs.push(format!("typedef struct {name} {name};"));
            return;
        };
        let tuple = item[open] == Tok::P("(".into());
        let mut c = Cur { t: item, i: open };
        let fields = match rust_fields(api, &c.group_items(), tuple) {
            Ok(f) => f,
            Err(why) => {
                api.left_out.push(format!("{kind} {name} ({why})"));
                api.known.remove(&name);
                return;
            }
        };
        if repr(attrs, "transparent") {
            // its one field's type, which it has the layout of
            match fields.as_slice() {
                [(_, t)] => api.aliases.push((name, t.clone())),
                _ => {
                    api.left_out.push(format!("struct {name} (transparent with no single field)"));
                    api.known.remove(&name);
                }
            }
            return;
        }
        // packed, packed(2), align(16): C's attributes for the same layout
        let mut layout = String::new();
        for r in reprs(attrs) {
            match r.split_once('(').map(|(w, n)| (w, n.trim_end_matches(')'))) {
                Some(("align", n)) => layout.push_str(&format!("__attribute__((aligned({n}))) ")),
                None if r == "packed" => layout.push_str("__attribute__((packed)) "),
                Some(("packed", "1")) => layout.push_str("__attribute__((packed)) "),
                Some(("packed", n)) => {
                    api.left_out.push(format!("{kind} {name} (packed to {n} bytes)"));
                    api.known.remove(&name);
                    return;
                }
                _ => {}
            }
        }
        api.typedefs.push(format!("typedef {kind} {name} {name};"));
        let text = format!("{kind} {layout}{name} {{\n{}}};\n", fields_text(&fields, "    "));
        api.bodies.push(Body { name, holds: fields.into_iter().map(|(_, t)| t).collect(), text });
    } else if words.contains(&"enum") && is_pub && item.iter().any(|t| *t == Tok::P("{".into())) && enum_has_data(item) {
        // with data, as RFC 2195 lays it out: repr(C) (a tag of its own type, then a union of each
        // variant's fields), or a primitive repr alone (a union of structs each starting with it)
        let Some(name) = item_name(item, &["enum"]) else { return };
        let wrapped = repr(attrs, "C");
        let Some(tag) = repr_int(attrs).or(wrapped.then_some("int")) else { return };
        let Some(open) = item.iter().position(|t| *t == Tok::P("{".into())) else { return };
        let mut c = Cur { t: item, i: open };
        let mut tags = Vec::new();
        let mut arms = String::new();
        let mut holds = Vec::new();
        let mut next: i128 = 0;
        let tn = format!("{name}_Tag");
        for v in c.group_items() {
            let v = bare(&v);
            let Some(Tok::Id(vn)) = v.first() else { continue };
            let Some(value) = variant_value(v, next) else {
                api.left_out.push(format!("enum {name} (variant {vn}'s value)"));
                api.known.remove(&name);
                return;
            };
            tags.push((vn.clone(), value));
            next = value.wrapping_add(1);
            let Some(g) = variant_data(v) else { continue };
            let tuple = v[g] == Tok::P("(".into());
            let mut vc = Cur { t: v, i: g };
            let fields = match rust_fields(api, &vc.group_items(), tuple) {
                Ok(f) => f,
                Err(why) => {
                    api.left_out.push(format!("enum {name} (variant {vn}'s {why})"));
                    api.known.remove(&name);
                    return;
                }
            };
            holds.extend(fields.iter().map(|(_, t)| t.clone()));
            if wrapped {
                arms.push_str(&format!("        struct {{\n{}        }} {vn};\n", fields_text(&fields, "            ")));
            } else {
                arms.push_str(&format!("    struct {{\n        {tn} tag;\n{}    }} {vn};\n", fields_text(&fields, "        ")));
            }
        }
        // (the tag's constants are Name_Variant, as a field-less enum's)
        api.enums.push((tn.clone(), tag.to_string(), tags, name.clone()));
        if wrapped {
            api.typedefs.push(format!("typedef struct {name} {name};"));
            let text = format!("struct {name} {{\n    {tn} tag;\n    union {{\n{arms}    }};\n}};\n");
            api.bodies.push(Body { name, holds, text });
        } else {
            api.typedefs.push(format!("typedef union {name} {name};"));
            let text = format!("union {name} {{\n    {tn} tag;\n{arms}}};\n");
            api.bodies.push(Body { name, holds, text });
        }
    } else if words.contains(&"enum") && is_pub {
        let Some(name) = item_name(item, &["enum"]) else { return };
        let tag = repr_int(attrs).or(repr(attrs, "C").then_some("int"));
        let Some(tag) = tag else { return };
        let Some(open) = item.iter().position(|t| *t == Tok::P("{".into())) else { return };
        let mut c = Cur { t: item, i: open };
        let mut vs = Vec::new();
        let mut next: i128 = 0;
        for v in c.group_items() {
            let v = bare(&v);
            let Some(Tok::Id(vn)) = v.first() else { continue };
            let Some(value) = variant_value(v, next) else {
                api.left_out.push(format!("enum {name} (variant {vn}'s value)"));
                api.known.remove(&name);
                return;
            };
            vs.push((vn.clone(), value));
            next = value.wrapping_add(1);
        }
        api.enums.push((name.clone(), tag.to_string(), vs, name));
    }
}

/// where an enum variant's fields start: its ( or {, not one in its value
fn variant_data(v: &[Tok]) -> Option<usize> {
    v.iter().take_while(|t| **t != Tok::P("=".into())).position(|t| *t == Tok::P("(".into()) || *t == Tok::P("{".into()))
}

/// an enum variant's value: what's after its =, else the next one; None when that isn't plain numbers
fn variant_value(v: &[Tok], next: i128) -> Option<i128> {
    v.iter().position(|t| *t == Tok::P("=".into())).map_or(Some(next), |eq| int_value(&v[eq + 1..]))
}

/// whether an enum item's variants hold data (a variant with parentheses or braces)
fn enum_has_data(item: &[Tok]) -> bool {
    let Some(open) = item.iter().position(|t| *t == Tok::P("{".into())) else { return false };
    let mut c = Cur { t: item, i: open };
    c.group_items().iter().any(|v| variant_data(bare(v)).is_some())
}

/// the integer a constant expression of literals comes to (-1, 0x10, 1 << 3, 4 * 1024 as usize), or
/// None when it's anything else: a name, say
pub(crate) fn int_value(t: &[Tok]) -> Option<i128> {
    let mut c = Cur { t, i: 0 };
    let v = int_expr(&mut c, 0)?;
    (c.i == t.len()).then_some(v)
}

/// operators binding tighter than `least`, over int_atoms
fn int_expr(c: &mut Cur, least: u32) -> Option<i128> {
    let mut v = int_atom(c)?;
    loop {
        let Some(Tok::P(op)) = c.peek() else { return Some(v) };
        let (op, binds) = match op.as_str() {
            "|" => ('|', 1),
            "^" => ('^', 2),
            "&" => ('&', 3),
            "<<" => ('<', 4),
            ">>" => ('>', 4),
            "+" => ('+', 5),
            "-" => ('-', 5),
            "*" => ('*', 6),
            "/" => ('/', 6),
            "%" => ('%', 6),
            _ => return Some(v),
        };
        if binds <= least {
            return Some(v);
        }
        c.i += 1;
        let w = int_expr(c, binds)?;
        v = match op {
            '|' => v | w,
            '^' => v ^ w,
            '&' => v & w,
            // (past 64 bits it's no value of a type C has)
            '<' => v.checked_mul(1i128.checked_shl(u32::try_from(w).ok().filter(|w| *w < 64)?)?)?,
            '>' => v.checked_shr(u32::try_from(w).ok()?)?,
            '+' => v.checked_add(w)?,
            '-' => v.checked_sub(w)?,
            '*' => v.checked_mul(w)?,
            '/' => v.checked_div(w)?,
            _ => v.checked_rem(w)?,
        };
    }
}

/// a literal, a negated one or one in parentheses, with any `as u8` after it
fn int_atom(c: &mut Cur) -> Option<i128> {
    let negative = c.eat("-");
    let mut v = if c.is("(") {
        int_value(c.group())?
    } else {
        let Some(Tok::Num(n)) = c.peek() else { return None };
        // (a literal can say its type: Rust's 1u8 and 0xffu32, Kotlin's 10L; none of those letters is a
        // digit)
        let n = n.find(['u', 'i', 'U', 'L']).map_or(n.as_str(), |k| &n[..k]);
        let (digits, radix) = match n.get(..2) {
            Some("0x") => (&n[2..], 16),
            Some("0b") => (&n[2..], 2),
            Some("0o") => (&n[2..], 8),
            _ => (n, 10),
        };
        let v = i128::from_str_radix(digits, radix).ok()?;
        c.i += 1;
        v
    };
    if negative {
        v = v.checked_neg()?;
    }
    while c.eat("as") {
        v = match c.id()?.as_str() {
            "u8" => v as u8 as i128,
            "i8" => v as i8 as i128,
            "u16" => v as u16 as i128,
            "i16" => v as i16 as i128,
            "u32" => v as u32 as i128,
            "i32" => v as i32 as i128,
            "u64" | "usize" => v as u64 as i128,
            "i64" | "isize" => v as i64 as i128,
            _ => return None,
        };
    }
    Some(v)
}

/// every .rs file under dir (a crate's src)
fn rust_files(dir: &Path, out: &mut Vec<String>) {
    let Ok(rd) = std::fs::read_dir(dir) else { return };
    let mut paths: Vec<_> = rd.filter_map(|e| e.ok().map(|e| e.path())).collect();
    paths.sort();
    for p in paths {
        if p.is_dir() {
            rust_files(&p, out);
        } else if p.extension().is_some_and(|x| x == "rs") {
            if let Ok(s) = std::fs::read_to_string(&p) {
                out.push(s);
            }
        }
    }
}

/// the C header of the Rust crate in dir
pub fn rust_header(dir: &Path, name: &str) -> String {
    let mut files = Vec::new();
    rust_files(&dir.join("src"), &mut files);
    rust_api(&files).header(name, &format!("Rust crate {name}"))
}

// ---------- Zig ----------

/// the C type of a Zig type (its tokens), or None
fn zig_ty(api: &Api, t: &[Tok]) -> Option<String> {
    let mut c = Cur { t, i: 0 };
    let ty = zig_ty_at(api, &mut c)?;
    (c.i == t.len()).then_some(ty)
}

fn zig_ty_at(api: &Api, c: &mut Cur) -> Option<String> {
    if c.eat("?") {
        // ?*T, ?*const fn: a nullable pointer, as C has them
        if !(c.is("*") || c.is("[")) {
            return None;
        }
    }
    if c.is("*") || c.is("[") {
        // *T, *const T, [*]T, [*c]T, [*:0]const u8
        let many = c.is("[");
        if many {
            let items = c.group_items();
            let ok = items.len() == 1 && matches!(items[0].first(), Some(Tok::P(p)) if p == "*");
            if !ok {
                return None;
            }
        } else {
            c.i += 1;
        }
        let constant = c.eat("const");
        if c.is_id("fn") {
            return zig_fn_ptr(api, c);
        }
        let inner = zig_ty_at(api, c)?;
        return Some(pointer_to(&inner, constant));
    }
    let name = c.id()?;
    let name = name.strip_prefix("std.").unwrap_or(&name).to_string();
    if c.eat(".") {
        // c.int and friends aren't the C header's: only plain names here
        return None;
    }
    if name == "void" {
        return Some("void".into());
    }
    if let Some(p) = prim(&name) {
        return Some(p.to_string());
    }
    api.known.contains(&name).then_some(name)
}

/// a field's type: zig_ty's, and an array [N]T (int32_t[3][2] for [3][2]i32)
fn zig_field_ty(api: &Api, t: &[Tok]) -> Option<String> {
    if let [Tok::P(o), Tok::Num(_), Tok::P(e), rest @ ..] = t {
        if o == "[" && e == "]" {
            let n = int_value(&t[1..2])?;
            let inner = zig_field_ty(api, rest)?;
            let at = inner.find('[').unwrap_or(inner.len());
            return Some(format!("{}[{n}]{}", &inner[..at], &inner[at..]));
        }
    }
    zig_ty(api, t)
}

/// fn (A, B) callconv(.c) R, after the pointer: a C function pointer type
fn zig_fn_ptr(api: &Api, c: &mut Cur) -> Option<String> {
    if !c.eat("fn") || !c.is("(") {
        return None;
    }
    let params = c.group_items();
    let mut ps = Vec::new();
    for p in &params {
        let ty = match p.iter().position(|t| *t == Tok::P(":".into())) {
            Some(k) => &p[k + 1..],
            None => &p[..],
        };
        ps.push(zig_ty(api, ty)?);
    }
    if c.eat("callconv") {
        c.skip_group();
    }
    let ret = zig_ty_at(api, c)?;
    let ps = if ps.is_empty() { "void".to_string() } else { ps.join(", ") };
    Some(format!("{ret} (*)({ps})"))
}

/// the C API of a Zig file: its export fns, extern structs and enum(T)s
fn zig_api(src: &str) -> Api {
    let t = lex(src);
    let mut known = BTreeSet::new();
    // pub const NAME = extern struct { ... }; / enum(c_int) { ... };
    let decl = |k: usize| -> Option<(String, usize)> {
        if t.get(k) != Some(&Tok::Id("const".into())) {
            return None;
        }
        let Some(Tok::Id(n)) = t.get(k + 1) else { return None };
        (t.get(k + 2) == Some(&Tok::P("=".into()))).then(|| (n.clone(), k + 3))
    };
    for k in 0..t.len() {
        if let Some((n, at)) = decl(k) {
            let extern_agg = t.get(at) == Some(&Tok::Id("extern".into())) && (t.get(at + 1) == Some(&Tok::Id("struct".into())) || t.get(at + 1) == Some(&Tok::Id("union".into())));
            let packed = t.get(at) == Some(&Tok::Id("packed".into())) && t.get(at + 1) == Some(&Tok::Id("struct".into())) && t.get(at + 2) == Some(&Tok::P("(".into()));
            let opaque = t.get(at) == Some(&Tok::Id("opaque".into()));
            if extern_agg || packed || opaque || (t.get(at) == Some(&Tok::Id("enum".into())) && t.get(at + 1) == Some(&Tok::P("(".into()))) {
                known.insert(n);
            }
        }
    }
    settled(known, |api| zig_items(api, &t, &decl))
}

/// zig_api's reading, given the declaration at a token (its name, and where its value starts)
fn zig_items(api: &mut Api, t: &[Tok], decl: &dyn Fn(usize) -> Option<(String, usize)>) {
    let mut k = 0;
    while k < t.len() {
        if let Some((n, at)) = decl(k) {
            if t.get(at) == Some(&Tok::Id("opaque".into())) {
                // an opaque type: an incomplete struct, which a pointer takes
                api.typedefs.push(format!("typedef struct {n} {n};"));
                let mut c = Cur { t, i: at + 1 };
                c.skip_group();
                k = c.i;
                continue;
            }
            if t.get(at) == Some(&Tok::Id("packed".into())) && t.get(at + 1) == Some(&Tok::Id("struct".into())) && t.get(at + 2) == Some(&Tok::P("(".into())) {
                // packed struct(uN): its backing integer's ABI, a typedef of it
                let mut c = Cur { t, i: at + 2 };
                let backing = c.group_items();
                match backing.first().and_then(|x| zig_ty(api, x)) {
                    Some(b) => api.aliases.push((n.clone(), b)),
                    None => {
                        api.left_out.push(format!("packed struct {n} (its backing integer)"));
                        api.known.remove(&n);
                    }
                }
                c.skip_group();
                k = c.i;
                continue;
            }
            if t.get(at) == Some(&Tok::Id("extern".into())) && (t.get(at + 1) == Some(&Tok::Id("struct".into())) || t.get(at + 1) == Some(&Tok::Id("union".into()))) {
                let kind = if t.get(at + 1) == Some(&Tok::Id("union".into())) { "union" } else { "struct" };
                let mut c = Cur { t, i: at + 2 };
                let mut fields = Vec::new();
                let mut ok = true;
                for f in c.group_items() {
                    let f = zig_field(&f);
                    let Some(colon) = f.iter().position(|x| *x == Tok::P(":".into())) else { continue };
                    let Some(Tok::Id(fname)) = f[..colon].last() else { continue };
                    // a default value (= ...) isn't part of the type
                    let end = f.iter().position(|x| *x == Tok::P("=".into())).unwrap_or(f.len());
                    match zig_field_ty(api, &f[colon + 1..end]) {
                        Some(ty) => fields.push((fname.clone(), ty)),
                        None => {
                            api.left_out.push(format!("{kind} {n} (field {fname}'s type)"));
                            ok = false;
                            break;
                        }
                    }
                }
                if ok {
                    api.typedefs.push(format!("typedef {kind} {n} {n};"));
                    let text = format!("{kind} {n} {{\n{}}};\n", fields_text(&fields, "    "));
                    api.bodies.push(Body { name: n, holds: fields.into_iter().map(|(_, t)| t).collect(), text });
                } else {
                    api.known.remove(&n);
                }
                k = c.i;
                continue;
            }
            if t.get(at) == Some(&Tok::Id("enum".into())) && t.get(at + 1) == Some(&Tok::P("(".into())) {
                let mut c = Cur { t, i: at + 1 };
                let tag = c.group_items();
                let tag = tag.first().and_then(|x| zig_ty(api, x)).unwrap_or("int".into());
                let mut vs = Vec::new();
                let mut next: i128 = 0;
                let mut ok = true;
                for v in c.group_items() {
                    let v = zig_field(&v);
                    let Some(Tok::Id(vn)) = v.first() else { continue };
                    if vn == "_" {
                        continue;
                    }
                    let Some(value) = variant_value(v, next) else {
                        api.left_out.push(format!("enum {n} (field {vn}'s value)"));
                        api.known.remove(&n);
                        ok = false;
                        break;
                    };
                    vs.push((vn.clone(), value));
                    next = value.wrapping_add(1);
                }
                if ok {
                    api.enums.push((n.clone(), tag, vs, n));
                }
                k = c.i;
                continue;
            }
        }
        if t.get(k) == Some(&Tok::Id("export".into())) && t.get(k + 1) == Some(&Tok::Id("fn".into())) {
            let Some(Tok::Id(name)) = t.get(k + 2) else {
                k += 1;
                continue;
            };
            let mut c = Cur { t, i: k + 3 };
            let params = c.group_items();
            let mut ps = Vec::new();
            let mut ok = true;
            for p in &params {
                let Some(colon) = p.iter().position(|x| *x == Tok::P(":".into())) else { continue };
                let pname = match p[..colon].last() {
                    Some(Tok::Id(n)) if n != "_" => n.clone(),
                    _ => format!("a{}", ps.len()),
                };
                match zig_ty(api, &p[colon + 1..]) {
                    Some(ty) => ps.push(declare(&ty, &pname)),
                    None => {
                        api.left_out.push(format!("fn {name} (parameter {pname}'s type)"));
                        ok = false;
                        break;
                    }
                }
            }
            if c.eat("callconv") {
                c.skip_group();
            }
            let s = c.i;
            while c.i < t.len() && !c.is("{") {
                c.i += 1;
            }
            if ok {
                match zig_ty(api, &t[s..c.i]) {
                    Some(r) => {
                        let ps = if ps.is_empty() { "void".to_string() } else { ps.join(", ") };
                        api.fns.push(format!("{}({ps})", declare(&r, name)));
                    }
                    None => api.left_out.push(format!("fn {name} (its return type)")),
                }
            }
            c.skip_group();
            k = c.i;
            continue;
        }
        k += 1;
    }
}

/// a field among a container's comma-separated items, without the declarations (fns, constants,
/// tests) that come before it: they end with a ; or their body, not a comma
fn zig_field(item: &[Tok]) -> &[Tok] {
    let mut rest = item;
    while let Some(Tok::Id(w)) = rest.first() {
        if !["pub", "const", "var", "fn", "inline", "noinline", "export", "extern", "threadlocal", "test", "comptime", "usingnamespace"].contains(&w.as_str()) {
            break;
        }
        // (a comptime field, name: T = v, is only in structs C can't see)
        let body = !rest.iter().take_while(|t| !matches!(t, Tok::P(p) if p == ";" || p == "{")).any(|t| matches!(t, Tok::Id(w) if w == "const" || w == "var" || w == "usingnamespace"));
        let mut c = Cur { t: rest, i: 0 };
        while c.i < rest.len() {
            if c.is("{") {
                c.skip_group();
                if body {
                    break;
                }
            } else if c.is("(") || c.is("[") {
                c.skip_group();
            } else if c.eat(";") {
                break;
            } else {
                c.i += 1;
            }
        }
        rest = &rest[c.i..];
    }
    rest
}

/// the C header of a Zig file
pub fn zig_header(file: &Path, name: &str) -> String {
    let src = std::fs::read_to_string(file).unwrap_or_default();
    zig_api(&src).header(name, &format!("Zig library {name}"))
}

#[cfg(test)]
mod tests {
    use super::*;

    /// does h compile as C?
    fn compiles(h: &str, name: &str) {
        let dir = std::env::temp_dir().join(format!("bolt-{name}-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let file = dir.join("x.h");
        std::fs::write(&file, h).unwrap();
        let o = std::process::Command::new("cc").args(["-fsyntax-only", "-std=c11", "-Wall", "-Werror", "-x", "c"]).arg(&file).output().unwrap();
        let _ = std::fs::remove_dir_all(&dir);
        assert!(o.status.success(), "the header doesn't compile:\n{}\n{h}", String::from_utf8_lossy(&o.stderr));
    }

    fn assert_has(h: &str, wants: &[&str]) {
        for want in wants {
            assert!(h.contains(want), "missing {want:?} in\n{h}");
        }
    }

    #[test]
    fn rust() {
        let src = r#"
use std::os::raw::c_char;
/// a point
#[repr(C)]
#[derive(Clone, Copy)]
pub struct Point { pub x: f64, pub y: f64 }

#[repr(u8)]
pub enum Mode { Off = 1, On }

#[no_mangle]
pub extern "C" fn rs_add(a: i32, b: i32) -> i32 { a + b }
#[no_mangle]
pub unsafe extern "C" fn rs_len(p: *const Point, n: usize, name: *const c_char) -> f64 { 0.0 }
#[unsafe(no_mangle)]
pub extern "C" fn rs_apply(f: extern "C" fn(i32) -> i32, x: i32, cb: Option<extern "C" fn(*mut Point)>) -> i32 { f(x) }
#[no_mangle]
pub extern "C" fn rs_mode(m: Mode, p: &mut Point) -> Mode { m }
pub fn not_exported(x: Vec<i32>) {}
#[no_mangle]
pub extern "C" fn rs_vec(x: Vec<i32>) {}
mod inner {
    #[no_mangle]
    pub extern "C" fn rs_inner() {}
}
impl Point { pub fn len(&self) -> f64 { 0.0 } }
"#;
        let h = rust_api(&[src.to_string()]).header("geo", "x");
        for want in [
            "typedef uint8_t Mode;",
            "    Mode_Off = 1,\n    Mode_On = 2,",
            "struct Point {\n    double x;\n    double y;\n};",
            "int32_t rs_add(int32_t a, int32_t b);",
            "double rs_len(const Point *p, size_t n, const char *name);",
            "int32_t rs_apply(int32_t (*f)(int32_t), int32_t x, void (*cb)(Point *));",
            "Mode rs_mode(Mode m, Point *p);",
            "void rs_inner(void);",
            "// left out: fn rs_vec (parameter x's type)",
        ] {
            assert!(h.contains(want), "missing {want:?} in\n{h}");
        }
        assert!(!h.contains("not_exported") && !h.contains(" len("), "{h}");
    }

    #[test]
    fn rust_repr_c() {
        // every #[repr(C)] type: a tuple and a unit struct, a union, enums with data (RFC 2195's
        // two layouts), a transparent struct, array fields; the header compiles as C
        let src = r#"
#[repr(C)]
pub struct Pair(pub i32, pub f32);
#[repr(C)]
pub struct Unit;
#[repr(C)]
pub union Bits { pub i: u32, pub f: f32 }
#[repr(C)]
pub struct Buf { pub data: [u8; 16], pub grid: [[i32; 2]; 3], pub n: usize }
#[repr(transparent)]
pub struct Meters(pub f64);
#[repr(C)]
pub enum Shape { Circle(f64), Rect { w: f32, h: f32 }, Empty }
#[repr(u8)]
pub enum Op { Push(i32), Pop, Swap { a: u8, b: u8 } }
#[no_mangle]
pub extern "C" fn area(s: Shape, p: *const Pair, u: *mut Unit, b: Bits, m: Meters) -> f64 { 0.0 }
#[no_mangle]
pub extern "C" fn run(o: Op, buf: *const Buf) {}
"#;
        let h = rust_api(&[src.to_string()]).header("rc", "x");
        for want in [
            "struct Pair {\n    int32_t _0;\n    float _1;\n};",
            "typedef struct Unit Unit;",
            "union Bits {\n    uint32_t i;\n    float f;\n};",
            "struct Buf {\n    uint8_t data[16];\n    int32_t grid[3][2];\n    size_t n;\n};",
            "typedef double Meters;",
            "    Shape_Circle = 0,\n    Shape_Rect = 1,\n    Shape_Empty = 2,",
            "struct Shape {\n    Shape_Tag tag;\n    union {\n        struct {\n            double _0;\n        } Circle;\n        struct {\n            float w;\n            float h;\n        } Rect;\n    };\n};",
            "union Op {\n    Op_Tag tag;\n    struct {\n        Op_Tag tag;\n        int32_t _0;\n    } Push;\n    struct {\n        Op_Tag tag;\n        uint8_t a;\n        uint8_t b;\n    } Swap;\n};",
            "double area(Shape s, const Pair *p, Unit *u, Bits b, Meters m);",
            "void run(Op o, const Buf *buf);",
        ] {
            assert!(h.contains(want), "missing {want:?} in\n{h}");
        }
        assert!(!h.contains("left out"), "{h}");
        compiles(&h, "rc");
    }

    #[test]
    fn rust_layouts() {
        // a constant expression is worked out whole, or the item is left out: never a wrong value or
        // size. Types in any order, packed and aligned ones, names that are C's words
        let src = r##"
#[repr(u32)]
pub enum Flag { #[default] A = 1 << 0, B = 1 << 4, C, D = 0x10u32 | (2 + 3) * 2, E = -1i32 as u32 }
#[repr(C)]
pub struct Outer { pub inner: Inner, pub grid: [Inner; 2] }
#[repr(C)]
pub struct Inner { pub data: [u8; 4 * 1024], pub int: i32, pub r#type: u8 }
#[repr(C, packed)]
pub struct Tight { #[cfg(not(any()))] pub a: u8, pub b: u32 }
#[repr(align(16), C)]
pub struct Wide(pub u8);
#[repr(transparent)]
pub struct Alias(pub Wrapped);
#[repr(transparent)]
pub struct Wrapped(pub i32);
#[repr(C)]
pub struct UsesBad { pub b: *const Bad }
#[repr(C)]
pub struct Bad { pub n: [u8; SIZE] }
#[repr(u8)]
pub enum Named { X = FIRST }
const TEXT: &str = r#"a " { quote"#;
const BRACE: [char; 2] = ['é', '{'];
const QUOTE: char = '\'';
#[unsafe(export_name = "c_side")]
pub extern fn rust_side(default: i32) {}
#[no_mangle]
pub extern "C" fn bad(x: *const Bad, y: *const UsesBad) {}
#[no_mangle]
pub fn not_c() {}
"##;
        let h = rust_api(&[src.to_string()]).header("rl", "x");
        assert_has(
            &h,
            &[
                "Flag_A = 1,\n    Flag_B = 16,\n    Flag_C = 17,\n    Flag_D = 26,\n    Flag_E = 4294967295,",
                "uint8_t data[4096];\n    int32_t int_;\n    uint8_t type;",
                "struct __attribute__((packed)) Tight {",
                "struct __attribute__((aligned(16))) Wide {",
                "void c_side(int32_t default_);",
                "// left out: struct Bad (field n's type)",
                "// left out: struct UsesBad (field b's type)",
                "// left out: enum Named (variant X's value)",
                "// left out: fn bad (parameter x's type)",
            ],
        );
        assert!(!h.contains("not_c") && !h.contains("rust_side"), "{h}");
        compiles(&h, "rl");
    }

    #[test]
    fn zig_containers() {
        // declarations among a container's fields aren't fields
        let src = r#"
pub const Outer = extern struct {
    inner: Inner,
    pub fn total(self: Outer) i32 { return if (self.inner.a < 3) 1 else 2; }
    test "t" {}
};
pub const Inner = extern struct {
    pub const zero = Inner{ .a = 0, .b = 0 };
    pub fn less(x: i32, y: i32) bool { return x < y; }
    a: i32,
    b: i32 = 1 << 3,
};
pub const Bits = enum(u8) { one = 1 << 0, two = 1 << 1, _, pub fn any(b: Bits) bool { return b == .one; } };
const text =
    \\an "unclosed { quote
;
export fn zg_sum(o: *const Outer, b: Bits) i32 { _ = b; return o.inner.a; }
"#;
        let h = zig_api(src).header("zc", "x");
        assert_has(&h, &["struct Outer {\n    Inner inner;\n};", "struct Inner {\n    int32_t a;\n    int32_t b;\n};", "enum {\n    Bits_one = 1,\n    Bits_two = 2,\n};", "int32_t zg_sum(const Outer *o, Bits b);"]);
        compiles(&h, "zc");
    }

    #[test]
    fn unfinished_source() {
        // a file cut off anywhere is for cargo or zig to report: reading it ends, whatever comes out
        let src = r##"#[repr(C)] pub struct P(pub i32); mod m { #[repr(u8)] pub enum E { A = 1 << 2, B(u8) } } #[no_mangle] pub extern "C" fn f(x: [u8; 2], y: Option<&P>) -> P { "é\"" ; r#"x"# ; 'é' ; '\'' }
pub const S = extern struct { a: [4]u8, pub fn g() void {} }; pub const F = packed struct(u8) { x: u8 }; const O = opaque {}; const N = enum(u8) { a = 1 }; export fn z(a: *const fn (i32) callconv(.c) i32) callconv(.c) void {}"##;
        for (at, _) in src.char_indices() {
            for part in [&src[..at], &src[at..]] {
                rust_api(&[part.to_string()]).header("u", "x");
                zig_api(part).header("u", "x");
            }
        }
    }

    #[test]
    fn zig() {
        let src = r#"
const std = @import("std");
pub const Point = extern struct { x: f64, y: f64 = 0 };
pub const Mode = enum(u8) { off = 1, on };
export fn zg_add(a: i32, b: i32) i32 { return a + b; }
export fn zg_len(p: *const Point, n: usize, name: [*:0]const u8) callconv(.c) f64 { _ = p; _ = n; _ = name; return 0; }
export fn zg_apply(f: *const fn (i32) callconv(.c) i32, x: i32) i32 { return f(x); }
export fn zg_slice(xs: []const i32) usize { return xs.len; }
export fn zg_mode(m: Mode, p: ?*Point) void { _ = m; _ = p; }
fn private(x: i32) i32 { return x; }
"#;
        let h = zig_api(src).header("geo", "x");
        for want in [
            "typedef uint8_t Mode;",
            "    Mode_off = 1,\n    Mode_on = 2,",
            "struct Point {\n    double x;\n    double y;\n};",
            "int32_t zg_add(int32_t a, int32_t b);",
            "double zg_len(const Point *p, size_t n, const uint8_t *name);",
            "int32_t zg_apply(int32_t (*f)(int32_t), int32_t x);",
            "void zg_mode(Mode m, Point *p);",
            "// left out: fn zg_slice (parameter xs's type)",
        ] {
            assert!(h.contains(want), "missing {want:?} in\n{h}");
        }
        assert!(!h.contains("private"), "{h}");
    }

    #[test]
    fn zig_extern() {
        // every extern type: an extern union, an opaque, a packed struct with a backing integer,
        // array fields; the header compiles as C
        let src = r#"
pub const Bits = extern union { i: u32, f: f32 };
pub const Handle = opaque {};
pub const Flags = packed struct(u8) { a: bool, b: bool, rest: u6 };
pub const Buf = extern struct { data: [16]u8, grid: [3][2]i32, n: usize };
export fn zg_use(b: Bits, h: *Handle, f: Flags, buf: *const Buf) void { _ = b; _ = h; _ = f; _ = buf; }
"#;
        let h = zig_api(src).header("ze", "x");
        for want in [
            "union Bits {\n    uint32_t i;\n    float f;\n};",
            "typedef struct Handle Handle;",
            "typedef uint8_t Flags;",
            "struct Buf {\n    uint8_t data[16];\n    int32_t grid[3][2];\n    size_t n;\n};",
            "void zg_use(Bits b, Handle *h, Flags f, const Buf *buf);",
        ] {
            assert!(h.contains(want), "missing {want:?} in\n{h}");
        }
        assert!(!h.contains("left out"), "{h}");
        compiles(&h, "ze");
    }
}

/// Windows: the Rust target whose static libraries link into what $CC builds (rustc's own host
/// there is MSVC's): llvm-mingw's clang (x86_64-w64-windows-gnu) takes gnullvm's, MinGW's gcc
/// (x86_64-w64-mingw32) gnu's. None elsewhere
pub(crate) fn rust_target() -> Option<String> {
    if !cfg!(windows) {
        return None;
    }
    let o = crate::build::c_compiler().arg("-dumpmachine").output().ok()?;
    let m = String::from_utf8_lossy(&o.stdout).trim().to_string();
    let arch = m.split('-').next()?;
    Some(format!("{arch}-pc-windows-{}", if m.ends_with("mingw32") { "gnu" } else { "gnullvm" }))
}
