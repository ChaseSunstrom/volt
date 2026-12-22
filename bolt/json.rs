// A JSON reader for the tools bolt reads output from (rustdoc's JSON): values, and lookups that give
// None for a missing key or another kind, so a reader written against one format version fails
// soft on another.
use std::collections::BTreeMap;

#[derive(Debug, Clone, PartialEq)]
pub enum Json {
    Null,
    Bool(bool),
    /// a number as written (rustdoc's ids and values are integers; callers parse what they need)
    Num(String),
    Str(String),
    Arr(Vec<Json>),
    Obj(BTreeMap<String, Json>),
}

impl Json {
    pub fn get(&self, key: &str) -> Option<&Json> {
        match self {
            Json::Obj(m) => m.get(key),
            _ => None,
        }
    }
    pub fn str(&self) -> Option<&str> {
        match self {
            Json::Str(s) => Some(s),
            _ => None,
        }
    }
    pub fn arr(&self) -> &[Json] {
        match self {
            Json::Arr(v) => v,
            _ => &[],
        }
    }
    pub fn obj(&self) -> Option<&BTreeMap<String, Json>> {
        match self {
            Json::Obj(m) => Some(m),
            _ => None,
        }
    }
    pub fn bool(&self) -> Option<bool> {
        match self {
            Json::Bool(b) => Some(*b),
            _ => None,
        }
    }
    /// a number, or a string of digits, as an index key (rustdoc's ids are numbers, its map keys strings)
    pub fn key(&self) -> Option<String> {
        match self {
            Json::Num(n) => Some(n.clone()),
            Json::Str(s) => Some(s.clone()),
            _ => None,
        }
    }
    pub fn is_null(&self) -> bool {
        matches!(self, Json::Null)
    }
}

pub fn parse(text: &str) -> Result<Json, String> {
    let mut p = Parser { b: text.as_bytes(), i: 0, depth: 0 };
    let v = p.value()?;
    p.ws();
    if p.i != p.b.len() {
        return Err(format!("JSON: text after the value at byte {}", p.i));
    }
    Ok(v)
}

/// arrays and objects this deep are refused instead of overflowing the stack
const MAX_DEPTH: usize = 512;

struct Parser<'a> {
    b: &'a [u8],
    i: usize,
    depth: usize,
}

impl Parser<'_> {
    fn ws(&mut self) {
        while self.i < self.b.len() && matches!(self.b[self.i], b' ' | b'\t' | b'\n' | b'\r') {
            self.i += 1;
        }
    }
    fn err<T>(&self, what: &str) -> Result<T, String> {
        Err(format!("JSON: {what} at byte {}", self.i))
    }
    fn lit(&mut self, word: &str, v: Json) -> Result<Json, String> {
        if self.b[self.i..].starts_with(word.as_bytes()) {
            self.i += word.len();
            return Ok(v);
        }
        self.err("an unknown word")
    }
    fn value(&mut self) -> Result<Json, String> {
        if self.depth == MAX_DEPTH {
            return self.err("arrays and objects too deep inside each other");
        }
        self.depth += 1;
        let v = self.any();
        self.depth -= 1;
        v
    }
    fn any(&mut self) -> Result<Json, String> {
        self.ws();
        match self.b.get(self.i) {
            None => self.err("the end of the text"),
            Some(b'n') => self.lit("null", Json::Null),
            Some(b't') => self.lit("true", Json::Bool(true)),
            Some(b'f') => self.lit("false", Json::Bool(false)),
            Some(b'"') => Ok(Json::Str(self.string()?)),
            Some(b'[') => {
                self.i += 1;
                let mut v = Vec::new();
                self.ws();
                if self.b.get(self.i) == Some(&b']') {
                    self.i += 1;
                    return Ok(Json::Arr(v));
                }
                loop {
                    v.push(self.value()?);
                    self.ws();
                    match self.b.get(self.i) {
                        Some(b',') => self.i += 1,
                        Some(b']') => {
                            self.i += 1;
                            return Ok(Json::Arr(v));
                        }
                        _ => return self.err("no , or ] in an array"),
                    }
                }
            }
            Some(b'{') => {
                self.i += 1;
                let mut m = BTreeMap::new();
                self.ws();
                if self.b.get(self.i) == Some(&b'}') {
                    self.i += 1;
                    return Ok(Json::Obj(m));
                }
                loop {
                    self.ws();
                    if self.b.get(self.i) != Some(&b'"') {
                        return self.err("an object key that isn't a string");
                    }
                    let k = self.string()?;
                    self.ws();
                    if self.b.get(self.i) != Some(&b':') {
                        return self.err("no : after an object key");
                    }
                    self.i += 1;
                    let v = self.value()?;
                    m.insert(k, v);
                    self.ws();
                    match self.b.get(self.i) {
                        Some(b',') => self.i += 1,
                        Some(b'}') => {
                            self.i += 1;
                            return Ok(Json::Obj(m));
                        }
                        _ => return self.err("no , or } in an object"),
                    }
                }
            }
            Some(c) if *c == b'-' || c.is_ascii_digit() => {
                let s = self.i;
                while self.i < self.b.len() && matches!(self.b[self.i], b'-' | b'+' | b'.' | b'e' | b'E' | b'0'..=b'9') {
                    self.i += 1;
                }
                let n = String::from_utf8_lossy(&self.b[s..self.i]).into_owned();
                // (Rust reads 01, 1. and +1 too, which JSON doesn't have)
                let whole = n.strip_prefix('-').unwrap_or(&n).split(['.', 'e', 'E']).next().unwrap_or("");
                if n.parse::<f64>().is_err() || whole.is_empty() || whole.len() > 1 && whole.starts_with('0') || n.contains(".e") || n.contains(".E") || n.ends_with('.') {
                    self.i = s;
                    return self.err("a number that isn't one");
                }
                Ok(Json::Num(n))
            }
            Some(_) => self.err("an unexpected character"),
        }
    }
    fn string(&mut self) -> Result<String, String> {
        self.i += 1;
        let mut out: Vec<u8> = Vec::new();
        loop {
            let Some(&c) = self.b.get(self.i) else { return self.err("an unterminated string") };
            self.i += 1;
            match c {
                b'"' => return String::from_utf8(out).map_err(|_| "JSON: a string that isn't UTF-8".to_string()),
                b'\\' => {
                    let Some(&e) = self.b.get(self.i) else { return self.err("an unterminated escape") };
                    self.i += 1;
                    match e {
                        b'n' => out.push(b'\n'),
                        b't' => out.push(b'\t'),
                        b'r' => out.push(b'\r'),
                        b'b' => out.push(8),
                        b'f' => out.push(12),
                        b'u' => {
                            let mut cp = self.hex4()?;
                            // a surrogate pair is one character (half of one is U+FFFD)
                            if (0xD800..0xDC00).contains(&cp) && self.b[self.i..].starts_with(b"\\u") {
                                let after = self.i;
                                self.i += 2;
                                let lo = self.hex4()?;
                                if (0xDC00..0xE000).contains(&lo) {
                                    cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00);
                                } else {
                                    self.i = after;
                                }
                            }
                            let ch = char::from_u32(cp).unwrap_or('\u{FFFD}');
                            let mut buf = [0u8; 4];
                            out.extend_from_slice(ch.encode_utf8(&mut buf).as_bytes());
                        }
                        b'"' | b'\\' | b'/' => out.push(e),
                        _ => return self.err("an unknown escape"),
                    }
                }
                _ if c < 0x20 => return self.err("a control character in a string"),
                _ => out.push(c),
            }
        }
    }
    fn hex4(&mut self) -> Result<u32, String> {
        let Some(h) = self.b.get(self.i..self.i + 4) else { return self.err("a short \\u escape") };
        let n = h.iter().try_fold(0, |n, c| Some(n * 16 + (*c as char).to_digit(16)?));
        self.i += 4;
        n.map_or_else(|| self.err("a bad \\u escape"), Ok)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_values() {
        let v = parse(r#"{"a": [1, -2.5e3, true, null], "b": {"c": "x\"é😀"}}"#).unwrap();
        assert_eq!(v.get("a").unwrap().arr().len(), 4);
        assert_eq!(v.get("a").unwrap().arr()[1], Json::Num("-2.5e3".into()));
        assert_eq!(v.get("b").and_then(|b| b.get("c")).and_then(Json::str), Some("x\"é😀"));
        assert!(parse("[1,").is_err());
        assert!(v.get("missing").is_none());
        let s = |t: &str| parse(t).unwrap().str().unwrap().to_string();
        assert_eq!(s(r#""\/\\\u0041\ud83d\ude00\ud83dA\ud83d\u0042""#), "/\\A\u{1F600}\u{FFFD}A\u{FFFD}B");
        for bad in ["01", "1.", "-", "+1", "1e", ".5", "1.e3", "--1", "1.2.3", r#""\q""#, r#""\u+123""#, r#""\u12""#, "\"a\nb\"", "\"a", "{\"a\" 1}", "{a: 1}", "[1,]", "nul", "1 2", ""] {
            assert!(parse(bad).is_err(), "{bad}");
        }
        for ok in ["0", "-0.5E+10", "10", "[]", "{}", " null "] {
            assert!(parse(ok).is_ok(), "{ok}");
        }
        assert!(parse(&"[".repeat(1 << 20)).unwrap_err().contains("too deep"));
    }
}
