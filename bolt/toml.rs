// TOML 1.1, as bolt.toml, bolt.lock and Cargo's manifests are written. Every value is read (dates and
// times as their text: nothing here computes with them), a table or key defined twice is refused, and
// errors name the line and column. `layout` also says where each header and entry sits in the text,
// for commands that edit a manifest in place.
use std::collections::BTreeMap;
use std::ops::Range;

#[derive(Clone, Debug, PartialEq)]
pub enum Value {
    Str(String),
    Int(i64),
    Float(f64),
    Bool(bool),
    /// a date, a time or both, as written
    Time(String),
    Array(Vec<Value>),
    Table(Table),
}

pub type Table = BTreeMap<String, Value>;

impl Value {
    pub fn as_str(&self) -> Option<&str> {
        match self {
            Value::Str(s) => Some(s),
            _ => None,
        }
    }
    pub fn as_table(&self) -> Option<&Table> {
        match self {
            Value::Table(t) => Some(t),
            _ => None,
        }
    }
    pub fn as_array(&self) -> Option<&[Value]> {
        match self {
            Value::Array(a) => Some(a),
            _ => None,
        }
    }
}

/// a `key = value` line's place in the text: the header it's under, its (dotted) key, and the bytes
/// from the key's start to the value's end
pub struct Entry {
    pub table: Vec<String>,
    pub key: Vec<String>,
    pub at: Range<usize>,
}

/// where a document's [headers] (not [[ ]] ones) and entries are, in order
#[derive(Default)]
pub struct Layout {
    pub headers: Vec<(Vec<String>, Range<usize>)>,
    pub entries: Vec<Entry>,
    /// where the [[ ]] headers start
    pub arrays: Vec<usize>,
}

/// while parsing: how each table came to be, which says who may still add to it
#[derive(Clone, Copy, PartialEq)]
enum Made {
    /// a parent of some [a.b] header: [a] may still define it
    Implicit,
    /// its own [header]
    Header,
    /// dotted keys (a.b = 1) under a header: only more dotted keys there add to it
    Dotted,
}

enum Node {
    Value(Value),
    Table(BTreeMap<String, Node>, Made),
    /// [[x]]
    Tables(Vec<BTreeMap<String, Node>>),
}

type Nodes = BTreeMap<String, Node>;

fn value_of(n: Node) -> Value {
    match n {
        Node::Value(v) => v,
        Node::Table(t, _) => Value::Table(table_of(t)),
        Node::Tables(v) => Value::Array(v.into_iter().map(|t| Value::Table(table_of(t))).collect()),
    }
}

fn table_of(t: Nodes) -> Table {
    t.into_iter().map(|(k, n)| (k, value_of(n))).collect()
}

/// arrays and inline tables this deep are refused instead of overflowing the stack
const MAX_DEPTH: usize = 128;
const TOO_DEEP: &str = "too many arrays and tables inside each other";

/// the parser: the text and the position in it
struct P<'a> {
    text: &'a str,
    s: &'a [u8],
    i: usize,
    depth: usize,
}

type R<T> = Result<T, String>;

impl P<'_> {
    fn err<T>(&self, msg: impl std::fmt::Display) -> R<T> {
        self.err_at(self.i, msg)
    }
    fn err_at<T>(&self, at: usize, msg: impl std::fmt::Display) -> R<T> {
        let before = &self.s[..at.min(self.s.len())];
        let line = before.iter().filter(|c| **c == b'\n').count() + 1;
        let start = before.iter().rposition(|c| *c == b'\n').map_or(0, |i| i + 1);
        // columns count characters: not a UTF-8 sequence's later bytes
        let col = before[start..].iter().filter(|c| **c & 0xC0 != 0x80).count() + 1;
        Err(format!("line {line}, column {col}: {msg}"))
    }
    fn peek(&self) -> Option<u8> {
        self.s.get(self.i).copied()
    }
    fn starts(&self, w: &str) -> bool {
        self.s[self.i..].starts_with(w.as_bytes())
    }
    /// a line break here, taken: \n or \r\n
    fn newline(&mut self) -> bool {
        let n = if self.starts("\n") { 1 } else if self.starts("\r\n") { 2 } else { 0 };
        self.i += n;
        n > 0
    }
    /// spaces, tabs and a comment; line breaks too when `lines`
    fn skip(&mut self, lines: bool) -> R<()> {
        loop {
            match self.peek() {
                Some(b' ' | b'\t') => self.i += 1,
                Some(b'\n' | b'\r') if lines => {
                    if !self.newline() {
                        return self.err("a carriage return without a line feed");
                    }
                }
                Some(b'#') => {
                    while self.peek().is_some() && !self.starts("\n") && !self.starts("\r\n") {
                        self.printable()?;
                        self.i += 1;
                    }
                }
                _ => return Ok(()),
            }
        }
    }
    /// strings and comments hold no control characters but tabs
    fn printable(&self) -> R<()> {
        match self.peek() {
            Some(c) if (c < 0x20 && c != b'\t') || c == 0x7F => self.err(format!("a control character (\\x{c:02x})")),
            _ => Ok(()),
        }
    }
    fn eat(&mut self, c: u8) -> bool {
        let y = self.peek() == Some(c);
        if y {
            self.i += 1;
        }
        y
    }
    /// a bare or quoted key
    fn key(&mut self) -> R<String> {
        self.skip(false)?;
        match self.peek() {
            Some(b'"' | b'\'') if self.starts("\"\"\"") || self.starts("'''") => self.err("a key can't be a multi-line string"),
            Some(b'"' | b'\'') => self.string(),
            _ => {
                let st = self.i;
                while self.peek().is_some_and(|c| c.is_ascii_alphanumeric() || c == b'_' || c == b'-') {
                    self.i += 1;
                }
                if st == self.i {
                    return self.err(format!("expected a key, found {}", self.found()));
                }
                Ok(self.text[st..self.i].to_string())
            }
        }
    }
    /// what's here, for an error
    fn found(&self) -> String {
        match self.text.get(self.i..).and_then(|t| t.chars().next()) {
            None => "the end of the file".into(),
            Some('\n' | '\r') => "the end of the line".into(),
            Some(c) => format!("'{}'", c.escape_debug()),
        }
    }
    /// a.b.c
    fn dotted(&mut self) -> R<Vec<String>> {
        let mut out = vec![self.key()?];
        loop {
            self.skip(false)?;
            if !self.eat(b'.') {
                return Ok(out);
            }
            if self.depth + out.len() >= MAX_DEPTH {
                return self.err(TOO_DEEP);
            }
            out.push(self.key()?);
        }
    }
    /// "...", '...', or either tripled (which spans lines): the basic ones with escapes
    fn string(&mut self) -> R<String> {
        let start = self.i;
        let q = self.s[self.i];
        let multi = self.starts("\"\"\"") || self.starts("'''");
        self.i += if multi { 3 } else { 1 };
        if multi {
            self.newline(); // one right after the quotes isn't part of the string
        }
        let mut out = String::new();
        loop {
            let from = self.i;
            while self.peek().is_some_and(|c| c != q && c != b'\\' && c != b'\n' && c != b'\r') {
                self.printable()?;
                self.i += 1;
            }
            out.push_str(&self.text[from..self.i]);
            match self.peek() {
                None => return self.err_at(start, "a string that never ends"),
                Some(c) if c == q && !multi => {
                    self.i += 1;
                    return Ok(out);
                }
                Some(c) if c == q => {
                    // up to two quotes just inside the closing three are the string's
                    let run = self.s[self.i..].iter().take_while(|c| **c == q).count().min(5);
                    self.i += run;
                    out.extend(std::iter::repeat_n(q as char, if run >= 3 { run - 3 } else { run }));
                    if run >= 3 {
                        return Ok(out);
                    }
                }
                Some(b'\\') if q == b'\'' => {
                    out.push('\\');
                    self.i += 1;
                }
                Some(b'\\') => self.escape(multi, &mut out)?,
                Some(_) if multi => {
                    if !self.newline() {
                        return self.err("a carriage return without a line feed");
                    }
                    out.push('\n');
                }
                Some(_) => return self.err_at(start, "a string that doesn't end on its line (one that spans lines takes three quotes)"),
            }
        }
    }
    /// a \ escape in a basic string
    fn escape(&mut self, multi: bool, out: &mut String) -> R<()> {
        let at = self.i;
        self.i += 1;
        // a \ at a line's end: that break and the white space after it aren't there
        if multi {
            let mark = self.i;
            while matches!(self.peek(), Some(b' ' | b'\t')) {
                self.i += 1;
            }
            if self.newline() {
                while matches!(self.peek(), Some(b' ' | b'\t')) || self.newline() {
                    if matches!(self.peek(), Some(b' ' | b'\t')) {
                        self.i += 1;
                    }
                }
                return Ok(());
            }
            self.i = mark;
        }
        let c = self.peek();
        self.i += 1;
        out.push(match c {
            Some(b'b') => '\u{8}',
            Some(b't') => '\t',
            Some(b'n') => '\n',
            Some(b'f') => '\u{c}',
            Some(b'r') => '\r',
            Some(b'e') => '\u{1b}',
            Some(b'"') => '"',
            Some(b'\\') => '\\',
            Some(c @ (b'x' | b'u' | b'U')) => {
                let n = match c {
                    b'x' => 2,
                    b'u' => 4,
                    _ => 8,
                };
                let hex = self.s.get(self.i..self.i + n).filter(|h| h.iter().all(u8::is_ascii_hexdigit));
                let ch = hex.and_then(|h| u32::from_str_radix(std::str::from_utf8(h).ok()?, 16).ok()).and_then(char::from_u32);
                let Some(ch) = ch else { return self.err_at(at, format!("\\{} takes {n} hex digits that name a character", c as char)) };
                self.i += n;
                ch
            }
            _ => return self.err_at(at, "an unknown escape (a \\ itself is \\\\, or use a '...' string, which has none)"),
        });
        Ok(())
    }
    /// one value
    fn value(&mut self) -> R<Value> {
        self.skip(false)?;
        match self.peek() {
            Some(b'"' | b'\'') => Ok(Value::Str(self.string()?)),
            Some(c @ (b'[' | b'{')) => {
                if self.depth >= MAX_DEPTH {
                    return self.err(TOO_DEEP);
                }
                self.depth += 1;
                self.i += 1;
                let v = if c == b'[' { self.array() } else { self.inline_table() };
                self.depth -= 1;
                v
            }
            _ => self.scalar(),
        }
    }
    /// an array's items, after its [
    fn array(&mut self) -> R<Value> {
        let mut items = Vec::new();
        loop {
            self.skip(true)?;
            if self.eat(b']') {
                return Ok(Value::Array(items));
            }
            items.push(self.value()?);
            self.skip(true)?;
            if !self.eat(b',') && self.peek() != Some(b']') {
                return self.err(format!("expected , or ] in the array, found {}", self.found()));
            }
        }
    }
    /// an inline table's entries, after its {
    fn inline_table(&mut self) -> R<Value> {
        let mut t = Nodes::new();
        loop {
            self.skip(true)?;
            if self.eat(b'}') {
                return Ok(Value::Table(table_of(t)));
            }
            let at = self.i;
            let path = self.dotted()?;
            if !self.eat(b'=') {
                return self.err(format!("expected = after the key, found {}", self.found()));
            }
            self.depth += path.len() - 1;
            let v = self.value()?;
            self.depth -= path.len() - 1;
            insert(&mut t, &path, v).or_else(|e| self.err_at(at, e))?;
            self.skip(true)?;
            if !self.eat(b',') && self.peek() != Some(b'}') {
                return self.err(format!("expected , or }} in the inline table, found {}", self.found()));
            }
        }
    }
    /// true, false, a number, a date or a time
    fn scalar(&mut self) -> R<Value> {
        let st = self.i;
        let word = |c: u8| c.is_ascii_alphanumeric() || matches!(c, b'_' | b'-' | b'+' | b'.' | b':');
        while self.peek().is_some_and(word) {
            self.i += 1;
        }
        // a date and its time may have a space between them
        if self.i - st == 10 && is_time(&self.text[st..self.i]) && self.peek() == Some(b' ') && self.s.get(self.i + 1).is_some_and(u8::is_ascii_digit) {
            self.i += 1;
            while self.peek().is_some_and(word) {
                self.i += 1;
            }
        }
        let w = &self.text[st..self.i];
        match w {
            "" => return self.err(format!("expected a value, found {}", self.found())),
            "true" => return Ok(Value::Bool(true)),
            "false" => return Ok(Value::Bool(false)),
            _ => {}
        }
        if is_time(w) {
            return Ok(Value::Time(w.to_string()));
        }
        number(w).or_else(|e| self.err_at(st, e))
    }
}

/// an integer (decimal, 0x, 0o, 0b) or a float
fn number(w: &str) -> R<Value> {
    let bad = |why: &str| Err(format!("'{w}' isn't a value{why}"));
    // _ only between digits
    let b = w.as_bytes();
    let hex = w.starts_with("0x");
    let digit = |i: usize| b.get(i).is_some_and(|c| c.is_ascii_digit() || hex && c.is_ascii_hexdigit());
    if (0..b.len()).any(|i| b[i] == b'_' && !(i > 0 && digit(i - 1) && digit(i + 1))) {
        return bad(if b[0].is_ascii_digit() { ": _ goes between two digits" } else { " (a string takes quotes)" });
    }
    let plain = w.replace('_', "");
    for (prefix, radix) in [("0x", 16), ("0o", 8), ("0b", 2)] {
        if let Some(d) = plain.strip_prefix(prefix) {
            if d.is_empty() || w.as_bytes().get(2) == Some(&b'_') || !d.chars().all(|c| c.is_digit(radix)) {
                return bad("");
            }
            return i64::from_str_radix(d, radix).map(Value::Int).or_else(|_| bad(": it doesn't fit in 64 bits"));
        }
    }
    let unsigned = plain.strip_prefix(['+', '-']).unwrap_or(&plain);
    if matches!(unsigned, "inf" | "nan") {
        return Ok(Value::Float(plain.parse().unwrap()));
    }
    // digits, a fraction, an exponent
    let digits = |s: &str| !s.is_empty() && s.bytes().all(|c| c.is_ascii_digit());
    let (mantissa, exp) = unsigned.split_once(['e', 'E']).map_or((unsigned, None), |(m, e)| (m, Some(e)));
    let (whole, frac) = mantissa.split_once('.').map_or((mantissa, None), |(w, f)| (w, Some(f)));
    if !digits(whole) || frac.is_some_and(|f| !digits(f)) || exp.is_some_and(|e| !digits(e.strip_prefix(['+', '-']).unwrap_or(e))) {
        return bad(if b[0].is_ascii_digit() || b.len() > 1 && matches!(b[0], b'+' | b'-') { "" } else { " (a string takes quotes)" });
    }
    if whole.len() > 1 && whole.starts_with('0') {
        return bad(": a number doesn't start with 0");
    }
    if frac.is_none() && exp.is_none() {
        return plain.parse().map(Value::Int).or_else(|_| bad(": it doesn't fit in 64 bits"));
    }
    Ok(Value::Float(plain.parse().unwrap()))
}

/// a date (1979-05-27), a time (07:32, 07:32:00.5), or both with T or a space between them, and
/// then maybe Z or an offset (+01:00)
fn is_time(w: &str) -> bool {
    let num = |s: &str, len: usize, lo: u32, hi: u32| s.len() == len && s.bytes().all(|c| c.is_ascii_digit()) && s.parse::<u32>().is_ok_and(|n| (lo..=hi).contains(&n));
    let date = |s: &str| {
        let [y, m, d] = s.split('-').collect::<Vec<_>>()[..] else { return false };
        if !num(y, 4, 0, 9999) || !num(m, 2, 1, 12) {
            return false;
        }
        let (y, m): (u32, usize) = (y.parse().unwrap(), m.parse().unwrap());
        let leap = y % 4 == 0 && (y % 100 != 0 || y % 400 == 0);
        num(d, 2, 1, [31, if leap { 29 } else { 28 }, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][m - 1])
    };
    let time = |s: &str| {
        let (hms, frac) = s.split_once('.').map_or((s, None), |(h, f)| (h, Some(f)));
        let p: Vec<&str> = hms.split(':').collect();
        let frac_ok = frac.is_none_or(|f| p.len() == 3 && !f.is_empty() && f.bytes().all(|c| c.is_ascii_digit()));
        frac_ok && (p.len() == 2 || p.len() == 3) && num(p[0], 2, 0, 23) && num(p[1], 2, 0, 59) && p.get(2).is_none_or(|s| num(s, 2, 0, 60))
    };
    if date(w) || time(w) {
        return true;
    }
    let (Some(d), Some(sep), Some(rest)) = (w.get(..10), w.as_bytes().get(10), w.get(11..)) else { return false };
    if !date(d) || !matches!(sep, b'T' | b't' | b' ') {
        return false;
    }
    let offset = |s: &str| s.split_once(':').is_some_and(|(h, m)| num(h, 2, 0, 23) && num(m, 2, 0, 59));
    match rest.strip_suffix(['Z', 'z']) {
        Some(t) => time(t),
        None => time(rest) || rest.rsplit_once(['+', '-']).is_some_and(|(t, o)| time(t) && offset(o)),
    }
}

/// sets t[a][b]...[last] = v, making the tables on the way (dotted keys)
fn insert(t: &mut Nodes, path: &[String], v: Value) -> R<()> {
    let (last, parents) = path.split_last().unwrap();
    let mut cur = t;
    for k in parents {
        cur = match cur.entry(k.clone()).or_insert_with(|| Node::Table(Nodes::new(), Made::Dotted)) {
            Node::Table(inner, Made::Dotted) => inner,
            Node::Table(..) | Node::Tables(_) => return Err(format!("'{k}' is already defined by its own [header]")),
            Node::Value(_) => return Err(format!("'{k}' already has a value")),
        };
    }
    if cur.contains_key(last) {
        return Err(format!("'{last}' is set twice"));
    }
    cur.insert(last.clone(), Node::Value(v));
    Ok(())
}

/// the table a header's path leads to, or (all but the last component) starts from: an array of
/// tables stands for its last one
fn step<'a>(cur: &'a mut Nodes, k: &String) -> R<&'a mut Nodes> {
    match cur.entry(k.clone()).or_insert_with(|| Node::Table(Nodes::new(), Made::Implicit)) {
        Node::Table(t, _) => Ok(t),
        Node::Tables(v) => Ok(v.last_mut().unwrap()),
        Node::Value(_) => Err(format!("'{k}' already has a value, so it isn't a table to add to")),
    }
}

/// what [path] or [[path]] defines, checked to be new
fn define(root: &mut Nodes, path: &[String], array: bool) -> R<()> {
    let (last, parents) = path.split_last().unwrap();
    let mut cur = root;
    for k in parents {
        cur = step(cur, k)?;
    }
    let name = path.join(".");
    match (cur.get_mut(last), array) {
        (None, false) => {
            cur.insert(last.clone(), Node::Table(Nodes::new(), Made::Header));
        }
        (None, true) => {
            cur.insert(last.clone(), Node::Tables(vec![Nodes::new()]));
        }
        (Some(Node::Table(_, made @ Made::Implicit)), false) => *made = Made::Header,
        (Some(Node::Tables(v)), true) => v.push(Nodes::new()),
        (Some(Node::Table(..)), false) => return Err(format!("[{name}] is defined twice")),
        (Some(Node::Table(..)), true) => return Err(format!("[[{name}]]: '{last}' is already a table, not an array of them")),
        (Some(Node::Tables(_)), false) => return Err(format!("[{name}]: '{last}' is an array of tables, so it's written [[{name}]]")),
        (Some(Node::Value(_)), _) => return Err(format!("'{last}' already has a value")),
    }
    Ok(())
}

/// a whole document as its root table
pub fn parse(src: &str) -> R<Table> {
    read(src).map(|(t, _)| t)
}

/// where everything is in a document that parses
pub fn layout(src: &str) -> R<Layout> {
    read(src).map(|(_, l)| l)
}

fn read(src: &str) -> R<(Table, Layout)> {
    let mut root = Nodes::new();
    let mut lay = Layout::default();
    // (a byte order mark is no part of the document)
    let mut p = P { text: src, s: src.as_bytes(), i: if src.starts_with('\u{feff}') { 3 } else { 0 }, depth: 0 };
    // the last header: the entries after it go in its table
    let mut header: Vec<String> = Vec::new();
    loop {
        p.skip(true)?;
        let at = p.i;
        let Some(c) = p.peek() else { return Ok((table_of(root), lay)) };
        if c == b'[' {
            p.i += 1;
            let array = p.eat(b'[');
            let path = p.dotted()?;
            if !p.eat(b']') || (array && !p.eat(b']')) {
                return p.err(format!("expected {} after the table's name, found {}", if array { "]]" } else { "]" }, p.found()));
            }
            define(&mut root, &path, array).or_else(|e| p.err_at(at, e))?;
            if array {
                lay.arrays.push(at);
            } else {
                lay.headers.push((path.clone(), at..p.i));
            }
            header = path;
        } else {
            let key = p.dotted()?;
            if !p.eat(b'=') {
                return p.err(format!("expected = after the key, found {}", p.found()));
            }
            let v = p.value()?;
            let mut t = &mut root;
            for k in &header {
                t = step(t, k).or_else(|e| p.err_at(at, e))?;
            }
            insert(t, &key, v).or_else(|e| p.err_at(at, e))?;
            lay.entries.push(Entry { table: header.clone(), key, at: at..p.i });
        }
        p.skip(false)?;
        if p.peek().is_some() && !p.newline() {
            return p.err(format!("expected the end of the line, found {}", p.found()));
        }
    }
}

/// write a string as a TOML basic string
pub fn quote(s: &str) -> String {
    let mut out = String::from("\"");
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\t' => out.push_str("\\t"),
            c if c.is_ascii_control() => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn manifest() {
        let t = parse(
            r#"
# comment
[package]
name = "app"   # trailing
version = '0.1.0'

[[bin]]
name = "app"
path = "src"

[[bin]]
name = "tool"

[dependencies]
geo = { path = "../geo" }
json = { git = "https://x/y.git", rev = "abc" }

[std]
none = false
flags = ["a",
         "b"]
n = 1_000
"#,
        )
        .unwrap();
        assert_eq!(t["package"].as_table().unwrap()["name"], Value::Str("app".into()));
        let bins = t["bin"].as_array().unwrap();
        assert_eq!(bins.len(), 2);
        assert_eq!(bins[1].as_table().unwrap()["name"], Value::Str("tool".into()));
        let deps = t["dependencies"].as_table().unwrap();
        assert_eq!(deps["json"].as_table().unwrap()["rev"], Value::Str("abc".into()));
        assert_eq!(t["std"].as_table().unwrap()["flags"].as_array().unwrap().len(), 2);
        assert_eq!(t["std"].as_table().unwrap()["n"], Value::Int(1000));
        assert!(parse("[a]\nx = 1\nx = 2").unwrap_err().contains("line 3"));
        assert!(parse("x = \"open").is_err());
    }

    /// x's value in a document of one line
    fn x(v: &str) -> Value {
        parse(&format!("x = {v}\n")).unwrap_or_else(|e| panic!("{v}: {e}")).remove("x").unwrap()
    }

    #[test]
    fn strings() {
        let s = |v: &str| x(v).as_str().unwrap().to_string();
        assert_eq!(s(r#""\b\t\n\f\r\e\"\\ \x41\u00e9\U0001F600""#), "\u{8}\t\n\u{c}\r\u{1b}\"\\ A\u{e9}\u{1F600}");
        assert_eq!(s(r"'C:\new\x'"), r"C:\new\x");
        // tripled quotes: a break right after them doesn't count, \ at a line's end joins lines, and
        // one or two quotes may sit against the closing three
        assert_eq!(s("\"\"\"\none\ntwo \\  \n\n   three\"\"\"\"\""), "one\ntwo three\"\"");
        assert_eq!(s("\'\'\'\r\na\\b \'\' c\r\nd\'\'\'"), "a\\b \'\' c\nd");
        assert_eq!(s("\"\"\"\"\"\""), "");
        for bad in [r#""\q""#, r#""\ud800""#, r#""\u+123""#, r#""\u12""#, "\"a\nb\"", "\"\"\"a", "\'a", "\"a\u{1}\"", "\"\"\"\"\"\"\"\"\"\"", "\"a\rb\""] {
            assert!(parse(&format!("x = {bad}\n")).is_err(), "{bad:?}");
        }
        // what quote writes reads back
        let all: String = (0..0x3000).filter_map(char::from_u32).collect();
        assert_eq!(s(&quote(&all)), all);
    }

    #[test]
    fn numbers_and_times() {
        for (t, n) in [("0", 0), ("-0", 0), ("+17", 17), ("1_000", 1000), ("0xdead_BEEF", 0xdeadbeef), ("0o755", 0o755), ("0b1101", 13), ("-9223372036854775808", i64::MIN)] {
            assert_eq!(x(t), Value::Int(n), "{t}");
        }
        for (t, n) in [("1.5", 1.5), ("-0.01", -0.01), ("5e+22", 5e22), ("6.626e-34", 6.626e-34), ("1E0_6", 1e6), ("-inf", f64::NEG_INFINITY)] {
            assert_eq!(x(t), Value::Float(n), "{t}");
        }
        assert!(matches!(x("nan"), Value::Float(n) if n.is_nan()));
        for t in ["1979-05-27", "07:32", "07:32:00.999", "1979-05-27T07:32:00Z", "1979-05-27 07:32:00.5-07:00", "2024-02-29t23:59:60z"] {
            assert_eq!(x(t), Value::Time(t.into()));
        }
        for bad in ["01", "1_", "_1", "1__0", "1_e5", "0x", "0x_1", "+0x1", "0b2", "1.", ".5", "1.e2", "1e", "--1", "9223372036854775808", "2023-02-29", "24:00:00", "1979-05-27T", "abc", "True", ""] {
            assert!(parse(&format!("x = {bad}\n")).is_err(), "{bad:?}");
        }
    }

    #[test]
    fn tables() {
        // dotted and quoted keys, tables that extend implicit ones, arrays of tables with subtables,
        // an inline table over several lines
        let t = parse("\u{feff}a.b.c = 1\r\na.\"d e\".f = 2\r\n[x.y.z]\nn = 1\n[x]\nm = 2\n[[p]]\n[p.q]\nk = 1\n[[p]]\nk = { r = [1, [2, 3,]], # one\n s.t = 4,\n }\n[ g . \'h\' ]\n").unwrap();
        let get = |path: &[&str]| path.iter().fold(&t, |t, k| t[*k].as_table().unwrap()).clone();
        assert_eq!(get(&["a", "b"])["c"], Value::Int(1));
        assert_eq!(get(&["a", "d e"])["f"], Value::Int(2));
        assert_eq!((get(&["x"])["m"].clone(), get(&["x", "y", "z"])["n"].clone()), (Value::Int(2), Value::Int(1)));
        let p = t["p"].as_array().unwrap();
        assert_eq!((p.len(), p[0].as_table().unwrap()["q"].as_table().unwrap().len()), (2, 1));
        assert_eq!(p[1].as_table().unwrap()["k"].as_table().unwrap()["s"].as_table().unwrap()["t"], Value::Int(4));
        assert!(get(&["g", "h"]).is_empty());
        let bad = [
            ("[a]\n[b]\n[a]\n", "line 3, column 1: [a] is defined twice"),
            ("a = 1\n[a]\n", "'a' already has a value"),
            ("[a]\nb.c = 1\n[a.b]\n", "[a.b] is defined twice"),
            ("[a.b]\n[a]\nb.c = 1\n", "'b' is already defined by its own [header]"),
            ("a = { b = 1 }\na.c = 2\n", "'a' already has a value"),
            ("a = [1]\n[[a]]\n", "'a' already has a value"),
            ("[[a]]\n[a]\n", "it's written [[a]]"),
            ("[a]\n[[a]]\n", "not an array of them"),
            ("a = 1 b = 2\n", "line 1, column 7: expected the end of the line, found 'b'"),
            ("\u{e9} = 1\n", "expected a key, found '\u{e9}'"),
            ("a = \n", "expected a value, found the end of the line"),
            ("a\n", "expected = after the key"),
            ("[a\n", "expected ] after the table\'s name"),
            ("[[a]\n", "expected ]] after the table\'s name"),
            ("a = [1 2]\n", "expected , or ] in the array, found '2'"),
            ("a = {b = 1, b = 2}\n", "column 13: 'b' is set twice"),
            ("x = '\u{e9}' y\n", "column 9"),
            ("# a\u{0}\n", "control character"),
            ("a = 1\rb = 2\n", "expected the end of the line"),
        ];
        for (doc, want) in bad {
            let e = parse(doc).unwrap_err();
            assert!(e.contains(want), "{doc:?}: {e}");
        }
        // nesting that would overflow the stack is an error
        for deep in [format!("a = {}", "[".repeat(1 << 20)), format!("a = {}", "{a=".repeat(1 << 20)), format!("a{} = 1", ".a".repeat(1 << 20))] {
            assert!(parse(&deep).unwrap_err().contains("inside each other"));
        }
    }

    #[test]
    fn where_things_are() {
        let src = "[a]  # one\nx = [1,\n 2] # two\n'y'.z = 1\n[[b]]\nx = 1\n";
        let l = layout(src).unwrap();
        assert_eq!(l.headers.len(), 1);
        assert_eq!(&src[l.headers[0].1.clone()], "[a]");
        let shown: Vec<(String, &str)> = l.entries.iter().map(|e| (format!("{}:{}", e.table.join("."), e.key.join(".")), &src[e.at.clone()])).collect();
        assert_eq!(shown, [("a:x".to_string(), "x = [1,\n 2]"), ("a:y.z".to_string(), "'y'.z = 1"), ("b:x".to_string(), "x = 1")]);
        assert_eq!(l.arrays, [src.find("[[b]]").unwrap()]);
    }
}
