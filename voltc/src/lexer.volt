// Source text to tokens: a port of bootstrap/lexer.rs (same tokens, spans and
// messages, so the two can be compared).

// a byte range [lo, hi) in source file `file` (an index into the loaded files)
struct span {
    file: u32 = 0;
    lo: u32 = 0;
    hi: u32 = 0;
}

// the smallest span covering both; keeps this's file, so both must come from the same file
attach fn to(this: span&, other: span) -> span {
    var lo = this.lo;
    if (other.lo < lo) {
        lo = other.lo;
    }
    var hi = this.hi;
    if (other.hi > hi) {
        hi = other.hi;
    }
    return { file: this.file, lo: lo, hi: hi };
}

// a secondary span in a diagnostic, underlined with its own text (like "declared here")
struct label {
    span: span;
    msg: std::string;
}

// an error (or warning) at a place in the source, with labelled secondary spans and `help: ...`
// lines; diag.volt renders it
struct diag {
    span: span;
    msg: std::string;
    warning: bool = false;
    labels: std::vec<label> = {};
    notes: std::vec<std::string> = {};
    diff: bool = false; // a type mismatch (expected A, found B): colour shows where A and B differ
    fixes: std::vec<fix> = {}; // edits that fix it (the language server's quick fixes)
}

// replace span with text: a quick fix
struct fix {
    title: std::string;
    span: span;
    text: std::string;
}

// the error every compiler phase returns: parsing stops at the first, checking at the first in each
// function
error compile_error {
    AT: diag,
}

// a compile_error at src[lo..hi] of file
fn fail(lo: usize, hi: usize, file: u32, msg: str) -> compile_error {
    return compile_error::AT({ span: { file: file, lo: @cast<u32>(lo), hi: @cast<u32>(hi) }, msg: std::string::from(msg) });
}

// a token's kind and value. INT holds the digits' value only (`-` is a separate PUNCT), STR the bytes after
// escapes, CHAR a code point, PUNCT one of PUNCTS; IDENT and BUILTIN point into the source text. FLOAT
// holds the decimal's nearest f64 and its nearest binary128 (an f128 constant's bits), each read from the text
enum tok {
    IDENT: str,
    INT: u128,
    FLOAT: (f64, u128),
    CHAR: u32,
    STR: std::string,
    BUILTIN: str, // @name
    PUNCT: str,
    EOF,
}

struct token {
    tok: tok;
    span: span;
    glued: bool; // no whitespace between this token and the previous one
}

// longest first. ">>" and ">>=" are left out on purpose: the parser joins glued '>' tokens,
// so `box<box<T>>` closes two generic lists
val PUNCTS: str[] = {
    "...", "..=", "<<=", "+%=", "-%=", "*%=", "::", "->", "=>", "..", "==", "!=", "<=", ">=", "&&", "||", "<<",
    "+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=", "++", "--", "+%", "-%", "*%", "??", "(", ")", "{", "}", "[",
    "]", "<", ">", ",", ";", ":", ".", "=", "+", "-", "*", "/", "%", "&", "|", "^", "~", "!", "?",
};

fn is_space(c: u8) -> bool {
    return c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == 11 || c == 12;
}
fn is_digit(c: u8) -> bool {
    return c >= '0' && c <= '9';
}
fn is_alpha(c: u8) -> bool {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z');
}
fn is_alnum(c: u8) -> bool {
    return is_alpha(c) || is_digit(c);
}
fn starts_with(s: str, p: str) -> bool {
    return s.len >= p.len && s[0..p.len] == p;
}

// the UTF-8 character starting at s[i]: its bytes and code point
fn utf8_at(s: str, i: usize) -> (len: usize, cp: u32) {
    val c = s[i];
    var n: usize = 1;
    var cp = @cast<u32>(c);
    if (c >= 0xf0) {
        n = 4;
        cp = @cast<u32>(c & 7);
    } else if (c >= 0xe0) {
        n = 3;
        cp = @cast<u32>(c & 15);
    } else if (c >= 0xc0) {
        n = 2;
        cp = @cast<u32>(c & 31);
    }
    if (i + n > s.len) {
        return (1, @cast<u32>(c));
    }
    var k: usize = 1;
    while (k < n) {
        cp = (cp << 6) | @cast<u32>(s[i + k] & 63);
        k++;
    }
    return (n, cp);
}

// how many bytes the UTF-8 character at s[i] takes, or 0 when the bytes there aren't one
fn utf8_len(s: str, i: usize) -> usize {
    val c = s[i];
    if (c < 0x80) {
        return 1;
    }
    var n: usize = 0;
    if (c >= 0xc2 && c < 0xe0) {
        n = 2;
    } else if (c >= 0xe0 && c < 0xf0) {
        n = 3;
    } else if (c >= 0xf0 && c < 0xf5) {
        n = 4;
    }
    if (n == 0 || i + n > s.len) {
        return 0;
    }
    for (k) in 1..n {
        if ((s[i + k] & 0xc0) != 0x80) {
            return 0;
        }
    }
    val second = s[i + 1];
    // overlong forms, UTF-16's surrogates, past U+10FFFF
    if ((c == 0xe0 && second < 0xa0) || (c == 0xed && second >= 0xa0) || (c == 0xf0 && second < 0x90) || (c == 0xf4 && second >= 0x90)) {
        return 0;
    }
    return n;
}

// the byte order mark some Windows editors start a UTF-8 file with
val BOM: str = "\xef\xbb\xbf";

// v in uppercase hex, at least `width` digits
fn append_hex(out: std::string&, v: u32, width: u32) -> void {
    var shift: u32 = 32;
    while (shift > 0) {
        shift -= 4;
        if (shift < width * 4 || (v >> shift) != 0) {
            out.push("0123456789ABCDEF"[@cast<usize>((v >> shift) & 15)]);
        }
    }
}

// the error for a character no token starts with, saying what it is when it doesn't show (a control
// character, a no-break space) or looks like another one (curly quotes, a full-width semicolon)
fn bad_char(src: str, i: usize, file: u32) -> compile_error {
    val c = src[i];
    val n = utf8_len(src, i);
    var msg: std::string = {};
    if (n == 0) {
        val bom = i == 0 && src.len > 1 && ((c == 0xff && src[1] == 0xfe) || (c == 0xfe && src[1] == 0xff));
        if (bom) {
            return with_help(fail(i, i + 2, file, "this file is UTF-16, and Volt source is UTF-8"), S("save it as UTF-8"));
        }
        msg.append("unexpected byte 0x");
        append_hex(&msg, @cast<u32>(c), 2);
        msg.append(": Volt source is UTF-8, and this isn't");
        return fail(i, i + 1, file, msg.as_str());
    }
    if (c < 0x20 || c == 0x7f) {
        msg.append("unexpected control character 0x");
        append_hex(&msg, @cast<u32>(c), 2);
        return fail(i, i + 1, file, msg.as_str());
    }
    msg.append("unexpected character '");
    msg.append(src[i..i + n]);
    msg.append("'");
    if (n == 1) {
        val e = fail(i, i + 1, file, msg.as_str());
        if (c != '#') {
            return e;
        }
        if (src[i..src.len].starts_with("#include")) {
            return with_help(e, S("a C header is imported with use { \"stdio.h\" } as c; and its names are c::printf"));
        }
        if (i + 1 < src.len && src[i + 1] == '[') {
            return with_help(e, S(ATTRIBUTES_HELP));
        }
        return with_help(e, S("a comment starts with //"));
    }
    val cp = utf8_at(src, i).cp;
    msg.append(" (U+");
    append_hex(&msg, cp, 4);
    msg.append(")");
    val e = fail(i, i + n, file, msg.as_str());
    if (cp >= 0x2018 && cp <= 0x201f) {
        return with_help(e, S("it's a curly quote, often from a web page or a word processor: Volt's quotes are \" and '"));
    }
    if (cp == 0xa0 || (cp >= 0x2000 && cp <= 0x200f) || cp == 0x202f || cp == 0x3000 || cp == 0xfeff) {
        return with_help(e, S("it's a special space that often comes along from a web page: use a plain one"));
    }
    if (cp == 0x37e || cp == 0xff1b) {
        return with_help(e, S("it only looks like ;"));
    }
    return e;
}

// tokenizes a whole file; the result always ends with EOF. Fails at the first bad character or literal
fn lex(src: str, file: u32) -> compile_error!std::vec<token> {
    var out: std::vec<token> = {};
    var i: usize = 0;
    if (starts_with(src, BOM)) {
        i = BOM.len;
    }
    var glued = false;
    while (i < src.len) {
        val c = src[i];
        if (is_space(c)) {
            i++;
            glued = false;
            continue;
        }
        if (c == '/' && i + 1 < src.len && src[i + 1] == '/') {
            while (i < src.len && src[i] != '\n') {
                i++;
            }
            glued = false;
            continue;
        }
        if (c == '/' && i + 1 < src.len && src[i + 1] == '*') {
            val start = i;
            i += 2;
            while (i + 1 < src.len && !(src[i] == '*' && src[i + 1] == '/')) {
                i++;
            }
            if (i + 1 >= src.len) {
                return fail(start, start + 2, file, "unterminated block comment");
            }
            i += 2;
            glued = false;
            continue;
        }
        // one token; its kind is decided by the first byte
        val start = i;
        var t: tok = tok::EOF;
        if (c == 'r' && i + 1 < src.len && src[i + 1] == '"') {
            // r"..." and r"""...""": raw, backslashes stay as written
            i++;
            t = try string_lit(src, &i, start, true, file);
        } else if (is_alpha(c) || c == '_') {
            while (i < src.len && (is_alnum(src[i]) || src[i] == '_')) {
                i++;
            }
            t = tok::IDENT(src[start..i]);
        } else if (c == '@') {
            i++;
            while (i < src.len && (is_alnum(src[i]) || src[i] == '_')) {
                i++;
            }
            if (i == start + 1) {
                return fail(start, i, file, "expected a builtin name after @");
            }
            t = tok::BUILTIN(src[start + 1..i]);
        } else if (is_digit(c)) {
            // after '.', only integers (t.0.1 is two tuple indexes, not a float)
            var after_dot = false;
            if (out.len > 0) {
                match (out.at(out.len - 1).tok) {
                    .PUNCT(p) => { after_dot = p == "."; },
                    default => {},
                }
            }
            t = try lex_number(src, &i, after_dot, start, file);
        } else if (c == '"') {
            t = try string_lit(src, &i, start, false, file);
        } else if (c == '\'') {
            i++;
            if (i >= src.len || src[i] == '\n' || src[i] == '\r') {
                return fail(start, start + 1, file, "unterminated char literal");
            }
            var v: u32 = 0;
            if (src[i] == '\\') {
                var bytes: std::string = {};
                try escape(src, &i, file, &bytes);
                val b = bytes.as_str();
                v = utf8_at(b, 0).cp;
            } else {
                if (utf8_len(src, i) == 0) {
                    return bad_char(src, i, file);
                }
                val ch = utf8_at(src, i);
                i += ch.len;
                v = ch.cp;
            }
            if (i >= src.len || src[i] != '\'') {
                return bad_char_lit(src, start, i, file);
            }
            i++;
            t = tok::CHAR(v);
        } else {
            val rest = src[i..src.len];
            var found = false;
            for (p) in PUNCTS {
                if (p[0] == c && starts_with(rest, p)) {
                    i += p.len;
                    t = tok::PUNCT(p);
                    found = true;
                    break;
                }
            }
            if (!found) {
                return bad_char(src, i, file);
            }
        }
        out.push({ tok: move t, span: { file: file, lo: @cast<u32>(start), hi: @cast<u32>(i) }, glued: glued }) catch @panic("out of memory");
        glued = true;
    }
    out.push({ tok: tok::EOF, span: { file: file, lo: @cast<u32>(src.len), hi: @cast<u32>(src.len) }, glued: false }) catch @panic("out of memory");
    return out;
}

// the error for a char literal from start that has no ' at i, after its first character: '' and
// 'more' (a string in another language's quotes) say what a char literal is
fn bad_char_lit(src: str, start: usize, i: usize, file: u32) -> compile_error {
    if (src[start + 1] == '\'') {
        return fail(start, start + 2, file, "a char literal holds one character: 'a'");
    }
    var end = i;
    while (end < src.len && src[end] != '\'' && src[end] != '\n' && src[end] != '\r') {
        end++;
    }
    if (end >= src.len || src[end] != '\'') {
        return fail(start, i, file, "expected ' to close char literal");
    }
    return with_help(fail(start, end + 1, file, "a char literal holds one character"), S("a string goes in double quotes: \"...\""));
}

// the value of a digit in any radix up to 36; 99 for a non-digit
fn digit_value(c: u8) -> u32 {
    if (is_digit(c)) {
        return @cast<u32>(c - '0');
    }
    if (c >= 'a' && c <= 'z') {
        return @cast<u32>(c - 'a') + 10;
    }
    if (c >= 'A' && c <= 'Z') {
        return @cast<u32>(c - 'A') + 10;
    }
    return 99;
}

extern "C" fn strtod(s: cstr, end: void*) -> f64;
extern "C" fn strtof(s: cstr, end: void*) -> f32;

// reads an int or float literal at src[*ip] and moves *ip past it. Takes 0x/0b/0o prefixes and drops `_`;
// with int_only (right after a `.`) it never reads a fraction or exponent. start is where the literal
// began, for the error span
fn lex_number(src: str, ip: usize&, int_only: bool, start: usize, file: u32) -> compile_error!tok {
    var i = *ip;
    var radix: u32 = 10;
    if (src[i] == '0' && i + 1 < src.len && (src[i + 1] == 'x' || src[i + 1] == 'b' || src[i + 1] == 'o')) {
        if (src[i + 1] == 'x') {
            radix = 16;
        } else if (src[i + 1] == 'b') {
            radix = 2;
        } else {
            radix = 8;
        }
        i += 2;
    }
    val digits_start = i;
    while (i < src.len && (is_alnum(src[i]) || src[i] == '_')) {
        // a decimal literal stops at `e` so the exponent is read below; other letters are kept and fail the
        // digit parse
        if (radix == 10 && (src[i] == 'e' || src[i] == 'E')) {
            break;
        }
        i++;
    }
    var is_float = false;
    if (radix == 10 && !int_only) {
        if (i + 1 < src.len && src[i] == '.' && is_digit(src[i + 1])) {
            is_float = true;
            i++;
            while (i < src.len && (is_digit(src[i]) || src[i] == '_')) {
                i++;
            }
        }
        if (i < src.len && (src[i] == 'e' || src[i] == 'E')) {
            var j = i + 1;
            if (j < src.len && (src[j] == '+' || src[j] == '-')) {
                j++;
            }
            if (j < src.len && is_digit(src[j])) {
                is_float = true;
                i = j;
                while (i < src.len && is_digit(src[i])) {
                    i++;
                }
            }
        }
    }
    *ip = i;
    if (is_float && i < src.len && (src[i] == 'f' || src[i] == 'F' || src[i] == 'l' || src[i] == 'L')) {
        // 1.5f, 1.5f32
        while (i < src.len && is_alnum(src[i])) {
            i++;
        }
        return typed_number(src[*ip..i], start, i, file);
    }
    // the digits without _
    var text: std::string = {};
    for (c) in src[digits_start..i] {
        if (c != '_') {
            text.push(c);
        }
    }
    if (is_float) {
        var full: std::string = {};
        for (c) in src[start..i] {
            if (c != '_') {
                full.push(c);
            }
        }
        return tok::FLOAT(strtod(full.c_str(), null), std::softfloat::parse128(full.as_str()));
    }
    var v: u128 = 0;
    var ok = text.len() > 0;
    val max: u128 = ~@cast<u128>(0); // ponytail: literals above i128::MAX don't check yet
    for (c) in text.as_str() {
        val d = digit_value(c);
        if (d >= radix || v > (max - @cast<u128>(d)) / @cast<u128>(radix)) {
            ok = false;
            break;
        }
        v = v * @cast<u128>(radix) + @cast<u128>(d);
    }
    if (!ok) {
        return bad_number(src[start..i], start, radix, file);
    }
    return tok::INT(v);
}

// the error for a number written with a type after its digits, as Rust and C do: 10u8, 10UL, 1.5f
fn typed_number(suffix: str, start: usize, end: usize, file: u32) -> compile_error {
    var msg = S("a number takes no type after its digits: '");
    msg.append(suffix);
    msg.append("'");
    return with_help(fail(start, end, file, msg.as_str()), S("it has the type it's used as; to give it one, val x: u8 = 10; or 10 as u8"));
}

// the error for a number literal (all of it, a 0x prefix and _ included) that isn't one: no digits, a
// type or another letter after them, a digit its radix doesn't have, or more than 128 bits
fn bad_number(text: str, start: usize, radix: u32, file: u32) -> compile_error {
    val end = start + text.len;
    var at: usize = 0;
    var kind = "decimal";
    if (radix != 10) {
        at = 2;
        kind = if (radix == 16) "hex" else if (radix == 2) "binary" else "octal";
    }
    var digits: usize = 0;
    for (k) in at..text.len {
        if (text[k] == '_') {
            continue;
        }
        if (digit_value(text[k]) < radix) {
            digits += 1;
            continue;
        }
        val rest = text[k..text.len];
        if (digits > 0 && (rest[0] == 'u' || rest[0] == 'i' || rest[0] == 'f' || rest[0] == 'U' || rest[0] == 'L' || rest[0] == 'l')) {
            return typed_number(rest, start, end, file);
        }
        var msg = S("'");
        msg.push(text[k]);
        msg.append("' isn't a digit of a ");
        msg.append(kind);
        msg.append(" number");
        return fail(start + k, start + k + 1, file, msg.as_str());
    }
    if (digits == 0) {
        var msg = S("a ");
        msg.append(kind);
        msg.append(" number needs digits after '");
        msg.append(text[0..2]);
        msg.append("'");
        return fail(start, end, file, msg.as_str());
    }
    return fail(start, end, file, "this number is too big: it doesn't fit in 128 bits");
}

// a string literal from its opening quote at src[*ip] (the token starts at start, before an r): "..."
// on one line, or """ multi-line. A raw one keeps its backslashes
fn string_lit(src: str, ip: usize&, start: usize, raw: bool, file: u32) -> compile_error!tok {
    var i = *ip;
    if (src[i..src.len].starts_with("\"\"\"")) {
        var m = try multiline(src, ip, start, raw, file);
        return tok::STR(move m);
    }
    i++;
    var s: std::string = {};
    loop {
        if (i >= src.len || src[i] == '\n') {
            return fail(start, i, file, "unterminated string");
        }
        if (src[i] == '"') {
            *ip = i + 1;
            return tok::STR(move s);
        }
        if (src[i] == '\\' && !raw) {
            try escape(src, &i, file, &s);
        } else {
            s.push(src[i]);
            i++;
        }
    }
}

// one line of a """ string: where it starts and ends in the source, and its bytes after escapes
struct ml_line {
    at: usize;
    end: usize;
    text: std::string;
}

// a """ string: the lines after the opening quotes up to a closing """ with only whitespace before it
// on its line. That whitespace comes off the start of every line (a line of only whitespace may have
// less), and the lines are joined with \n; a \r\n line ending counts as \n
fn multiline(src: str, ip: usize&, start: usize, raw: bool, file: u32) -> compile_error!std::string {
    var i = *ip + 3;
    val open = i;
    while (i < src.len && (src[i] == ' ' || src[i] == '\t' || src[i] == '\r')) {
        i++;
    }
    if (i >= src.len) {
        return fail(start, open, file, "unterminated multi-line string");
    }
    if (src[i] != '\n') {
        return fail(start, i + 1, file, "a multi-line string starts on the line after its \"\"\"");
    }
    i++;
    var lines: std::vec<ml_line> = {};
    loop {
        val at = i;
        var end = i;
        var text: std::string = {};
        loop {
            if (i >= src.len) {
                return fail(start, open, file, "unterminated multi-line string");
            }
            val c = src[i];
            if (c == '\n') {
                end = i;
                break;
            }
            if (c == '\r' && i + 1 < src.len && src[i + 1] == '\n') {
                end = i;
                i++;
                break;
            }
            if (c == '"' && src[i..src.len].starts_with("\"\"\"")) {
                val indent = src[at..i];
                if (!spaces(indent)) {
                    return fail(i, i + 3, file, "the closing \"\"\" goes on a line of its own");
                }
                *ip = i + 3;
                var out: std::string = {};
                var first = true;
                for (l&) in lines.items() {
                    if (!first) {
                        out.push('\n');
                    }
                    first = false;
                    val line = src[l.at..l.end];
                    val t = l.text.as_str();
                    if (line.starts_with(indent)) {
                        out.append(t[indent.len..t.len]);
                    } else if (!spaces(line)) {
                        return fail(l.at, l.end, file, "this line is indented less than the closing \"\"\"");
                    }
                }
                return out;
            }
            if (c == '\\' && !raw) {
                try escape(src, &i, file, &text);
            } else {
                text.push(c);
                i++;
            }
        }
        i++;
        lines.push({ at: at, end: end, text: move text });
    }
}

// only spaces and tabs (or nothing)
fn spaces(s: str) -> bool {
    for (k) in 0..s.len {
        if (s[k] != ' ' && s[k] != '\t') {
            return false;
        }
    }
    return true;
}

// decodes the backslash escape at src[*ip] and moves *ip past it; its bytes (`\u{...}` as UTF-8) go into out
fn escape(src: str, ip: usize&, file: u32, out: std::string&) -> compile_error!void {
    val at = *ip;
    var i = at + 1; // backslash
    if (i >= src.len) {
        return fail(at, i, file, "unterminated escape");
    }
    val c = src[i];
    i++;
    *ip = i;
    if (c == 'n') {
        out.push('\n');
    } else if (c == 't') {
        out.push('\t');
    } else if (c == 'r') {
        out.push('\r');
    } else if (c == '0') {
        out.push(0);
    } else if (c == '\\' || c == '"' || c == '\'') {
        out.push(c);
    } else if (c == 'x') {
        if (i + 2 > src.len || digit_value(src[i]) >= 16 || digit_value(src[i + 1]) >= 16) {
            return fail(at, i, file, "\\x takes two hex digits: \\x41");
        }
        out.push(@cast<u8>(digit_value(src[i]) * 16 + digit_value(src[i + 1])));
        *ip = i + 2;
    } else if (c == 'u') {
        if (i >= src.len || src[i] != '{') {
            return fail(at, i, file, "\\u takes a code point in braces: \\u{e9}");
        }
        var end = i;
        while (end < src.len && src[end] != '}' && src[end] != '"' && src[end] != '\n') {
            end++;
        }
        if (end >= src.len || src[end] != '}') {
            return fail(at, i + 1, file, "unterminated \\u{");
        }
        var cp: u32 = 0;
        var ok = end > i + 1 && end - i - 1 <= 8;
        for (h) in src[i + 1..end] {
            if (digit_value(h) >= 16) {
                ok = false;
            } else if (ok) {
                cp = cp * 16 + digit_value(h);
            }
        }
        if (!ok || cp > 0x10ffff || (cp >= 0xd800 && cp < 0xe000)) {
            return fail(at, end + 1, file, "bad \\u escape: it takes a code point in hex, up to 10FFFF");
        }
        *ip = end + 1;
        push_utf8(out, cp);
    } else {
        val n = utf8_len(src, at + 1);
        if (n == 0 || c < 0x20) {
            return with_help(fail(at, at + 1, file, "nothing to escape after this \\"), S("a backslash itself is \\\\"));
        }
        var msg = std::string::from("unknown escape \\");
        msg.append(src[at + 1..at + 1 + n]);
        return with_help(fail(at, at + 1 + n, file, msg.as_str()), S("the escapes are \\n \\t \\r \\0 \\\" \\' \\x41 \\u{e9} and \\\\ (a backslash)"));
    }
}

// appends code point cp encoded as UTF-8
fn push_utf8(out: std::string&, cp: u32) -> void {
    if (cp < 0x80) {
        out.push(@cast<u8>(cp));
    } else if (cp < 0x800) {
        out.push(@cast<u8>(0xc0 | (cp >> 6)));
        out.push(@cast<u8>(0x80 | (cp & 63)));
    } else if (cp < 0x10000) {
        out.push(@cast<u8>(0xe0 | (cp >> 12)));
        out.push(@cast<u8>(0x80 | ((cp >> 6) & 63)));
        out.push(@cast<u8>(0x80 | (cp & 63)));
    } else {
        out.push(@cast<u8>(0xf0 | (cp >> 18)));
        out.push(@cast<u8>(0x80 | ((cp >> 12) & 63)));
        out.push(@cast<u8>(0x80 | ((cp >> 6) & 63)));
        out.push(@cast<u8>(0x80 | (cp & 63)));
    }
}
