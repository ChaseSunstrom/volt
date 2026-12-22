// What the language server offers while a program is being typed: completion and signature help. Both
// read the text before the cursor, which seldom parses, against the last check of the program that did
// (lsp.volt is the server).

// ---------- the text as it is being typed ----------

// a text's tokens, whatever state it's in: from what can't be lexed (an unterminated string, a stray
// character) to its line's end is left out, blanked in a copy that keeps every offset
struct lsp_toks {
    text: std::string; // the tokens point into it
    toks: std::vec<token> = {};
    gaps: std::vec<span> = {}; // what's left out
}

fn lex_typed(src: str) -> lsp_toks {
    var t: lsp_toks = { text: S(src) };
    while (t.gaps.len < 100) {
        t.toks = lex(t.text.as_str(), 0) catch |e| {
            var at = @cast<usize>(err_diag(&e).span.lo);
            if (at >= t.text.len()) {
                at = t.text.len() - 1; // (it needs something after its end)
            }
            var end = at;
            while (end < t.text.len() && (end == at || t.text.as_str()[end] != '\n')) {
                t.text[end] = ' ';
                end += 1;
            }
            put(&t.gaps, { lo: @cast<u32>(at), hi: @cast<u32>(end) });
            continue;
        };
        break;
    }
    return t;
}

// what the end of src is inside of (t: its tokens)
val IN_CODE: u8 = 0;
val IN_STRING: u8 = 1; // or a char
val IN_COMMENT: u8 = 2;

fn inside_at_end(src: str, t: lsp_toks&) -> u8 {
    for (g&) in t.gaps.items() {
        val rest = src[@cast<usize>(g.lo)..];
        if (starts_with(rest, "/*")) {
            return IN_COMMENT;
        }
        // (one of a single line is left open by its line's end; the next line is code)
        if (starts_with(rest, "\"\"\"") || starts_with(rest, "r\"\"\"")) {
            return IN_STRING;
        }
        if (@cast<usize>(g.hi) == src.len && (rest[0] == '"' || rest[0] == '\'' || starts_with(rest, "r\""))) {
            return IN_STRING;
        }
    }
    // a // after the last token, on the last line
    val text = t.text.as_str();
    var i: usize = 0;
    for (k&) in t.toks.items() {
        if (k.span.hi > k.span.lo) { // (not the end's)
            i = @cast<usize>(k.span.hi);
        }
    }
    while (i < text.len) {
        val rest = text[i..];
        if (starts_with(rest, "//")) {
            i += rest.find("\n") ?? return IN_COMMENT;
        } else if (starts_with(rest, "/*")) {
            i += (rest[2..].find("*/") ?? return IN_COMMENT) + 4;
        } else {
            i += 1;
        }
    }
    return IN_CODE;
}

// ---------- what an expression's text is ----------
// Completion after `x.` and signature help work on text that doesn't parse: what a chain (a name,
// then .field, ->field, .method(..), [i]) is a value of is read from its tokens and what's declared.

fn is_punct(toks: std::vec<token>&, i: usize, p: str) -> bool {
    return i < toks.len && (punct_of(&toks.at(i).tok) ?? "") == p;
}

// the name token i is (a keyword isn't one, but `this` is a value like a name)
fn name_tok(toks: std::vec<token>&, i: usize) -> str? {
    if (i >= toks.len) {
        return null;
    }
    match (toks.at(i).tok) {
        .IDENT(n) => {
            if (n == "this" || !is_keyword(n)) {
                return n;
            }
            return null;
        },
        default => { return null; },
    }
}

// the bracket matching the closing one at toks[i], (, [ or {
fn open_of(toks: std::vec<token>&, i: usize) -> usize? {
    var depth = 0;
    var k = i + 1;
    while (k > 0) {
        k -= 1;
        val p = punct_of(&toks.at(k).tok) ?? continue;
        if (p == ")" || p == "]" || p == "}") {
            depth += 1;
        } else if (p == "(" || p == "[" || p == "{") {
            depth -= 1;
            if (depth == 0) {
                return k;
            }
        }
    }
    return null;
}

// the bracket matching the opening one at toks[i]
fn close_of(toks: std::vec<token>&, i: usize) -> usize? {
    var depth = 0;
    for (k) in i..toks.len {
        val p = punct_of(&toks.at(k).tok) ?? continue;
        if (p == "(" || p == "[" || p == "{") {
            depth += 1;
        } else if (p == ")" || p == "]" || p == "}") {
            depth -= 1;
            if (depth == 0) {
                return k;
            }
        }
    }
    return null;
}

// whether toks[i] can end generic arguments
fn is_args_end(toks: std::vec<token>&, i: usize) -> bool {
    return is_punct(toks, i, ">") || is_punct(toks, i, ">>");
}

// the < of the generic arguments that end at the > toks[i] (`max<i32>(`): names, types' marks and
// numbers between; null when it's a comparison
fn args_open(toks: std::vec<token>&, i: usize) -> usize? {
    var depth = 0;
    var k = i + 1;
    while (k > 0) {
        k -= 1;
        match (toks.at(k).tok) {
            .PUNCT(p) => {
                if (p == ">") {
                    depth += 1;
                } else if (p == ">>") {
                    depth += 2; // vec<vec<i32>>
                } else if (p == "<") {
                    depth -= 1;
                    if (depth == 0) {
                        return k;
                    }
                } else if (p != "::" && p != "," && p != "*" && p != "&" && p != "?" && p != "[" && p != "]" && p != "!" && p != "..") {
                    return null;
                }
            },
            .IDENT(n) => {},
            .INT(n) => {},
            default => { return null; },
        }
    }
    return null;
}

// the first token of the chain that ends at toks[end]; null when no chain does
fn chain_start(toks: std::vec<token>&, end: usize) -> usize? {
    var i = end;
    loop {
        // one link, right to left: its calls' and indexes' brackets, then its name
        while (is_punct(toks, i, ")") || is_punct(toks, i, "]")) {
            val o = open_of(toks, i) ?? return null;
            var before = o;
            if (o > 0 && is_args_end(toks, o - 1)) {
                before = args_open(toks, o - 1) ?? o; // f<T>(..)
            }
            if (before == 0 || !(name_tok(toks, before - 1) != null || is_punct(toks, before - 1, ")") || is_punct(toks, before - 1, "]"))) {
                if (is_punct(toks, i, ")")) {
                    return o; // (an expression)
                }
                return null;
            }
            i = before - 1;
        }
        name_tok(toks, i) ?? return null;
        if (i < 2 || !(is_punct(toks, i - 1, ".") || is_punct(toks, i - 1, "->") || is_punct(toks, i - 1, "::"))) {
            return i;
        }
        i -= 2;
    }
}

// where something is being typed: the tokens before it, and its place in the last check
struct lsp_here {
    c: checker&;
    toks: std::vec<token>&;
    file: u32;
    at: usize;                   // in the text that was checked...
    checked: std::vec<token>&;   // ...and that one's tokens
    around: span?;               // the fn it's in
}

fn here_of(doc: lsp_doc&, toks: std::vec<token>&, at: usize) -> lsp_here {
    val c = &*doc.chk;
    val was = checked_at(doc, at);
    return { c: c, toks: toks, file: doc.file, at: was, checked: doc.src->toks.at(@cast<usize>(doc.file)), around: c.lsp_fn_around(doc.file, was) };
}

// where offset at of doc's text is in the text that was checked; inside an edit, where that starts
fn checked_at(doc: lsp_doc&, at: usize) -> usize {
    val s = shift_of(doc.text.as_str(), doc.chk->files.at(@cast<usize>(doc.file)).text);
    return s.moved(at) ?? s.head;
}

// whether local l can be named here: it's declared before, in the same fn, and what it's declared
// in hasn't ended
attach fn sees(this: lsp_here&, l: lsp_local&) -> bool {
    val f = this.around ?? return false;
    val lo = @cast<usize>(l.def.lo);
    if (l.def.file != this.file || l.def.lo < f.lo || l.def.hi > f.hi || lo > this.at) {
        return false;
    }
    var i: usize = 0; // the first token from it on
    var end = this.checked.len;
    while (i < end) {
        val mid = (i + end) / 2;
        if (@cast<usize>(this.checked.at(mid).span.lo) < lo) {
            i = mid + 1;
        } else {
            end = mid;
        }
    }
    var braces = 0;
    var parens = 0;
    var bound = false; // it's in parentheses (a parameter, a for's binding): the next block is its own
    while (i < this.checked.len && @cast<usize>(this.checked.at(i).span.hi) <= this.at) {
        val p = punct_of(&this.checked.at(i).tok) ?? "";
        i += 1;
        if (p == "(") {
            parens += 1;
        } else if (p == ")") {
            parens -= 1;
            if (parens < 0 && braces == 0) {
                parens = 0;
                bound = true;
            }
        } else if (p == ";" && braces == 0) {
            bound = false; // (val (a, b) = f();)
        } else if (p == "{") {
            braces += 1;
        } else if (p == "}") {
            braces -= 1;
            if (braces < 0 || (bound && braces == 0)) {
                return false;
            }
        }
    }
    return true;
}

// the local a name means here: the last one declared of those it can
attach fn local(this: lsp_here&, name: str) -> lsp_local* {
    var best: lsp_local* = null;
    for (l&) in this.c.lsp_locals.items() {
        if (l.name == name && (best == null || l.def.lo >= best->def.lo) && this.sees(l)) {
            best = l;
        }
    }
    return best;
}

// what the chain at toks[lo..hi] is a value of; null when that can't be told
attach fn chain_type(this: lsp_here&, lo: usize, hi: usize) -> u32? {
    val c = this.c;
    val toks = this.toks;
    var i = lo;
    var t: u32? = null;
    if (is_punct(toks, lo, "(")) {
        val close = close_of(toks, lo) ?? return null;
        t = this.inner_type(lo + 1, close);
        i = close + 1;
    } else {
        // a local, or a global or fn by its path
        var head: std::string = {}; // the path's namespace or type
        var name = name_tok(toks, lo) ?? return null;
        i = lo + 1;
        while (i + 1 < hi && is_punct(toks, i, "::")) {
            if (head.len() > 0) {
                head.append("::");
            }
            head.append(name);
            name = name_tok(toks, i + 1) ?? return null;
            i += 2;
        }
        var path = S(name);
        if (head.len() > 0) {
            path = fmt2("{}::{}", copy head, S(name));
        }
        i = past_args(toks, i);
        if (i < hi && is_punct(toks, i, "(")) {
            var ds = c.lsp_callees(path.as_str());
            if (ds.len == 0) {
                ds = c.lsp_statics(head.as_str(), name);
            }
            if (ds.len == 0) {
                return null;
            }
            t = c.returns(*ds.at(0), null);
            i = (close_of(toks, i) ?? return null) + 1;
        } else {
            val l = this.local(path.as_str());
            if (l) {
                t = l->ty;
            } else {
                t = c.global_type(path.as_str());
            }
        }
    }
    while (i < hi) {
        val now = t ?? return null;
        val bare = c.t.ref_inner(now) ?? now;
        if (is_punct(toks, i, "[")) {
            t = c.element(bare);
            i = (close_of(toks, i) ?? return null) + 1;
            continue;
        }
        var of = bare;
        if (is_punct(toks, i, "->")) {
            of = c.pointee(bare) ?? return null;
        } else if (!is_punct(toks, i, ".")) {
            return null;
        }
        val name = name_tok(toks, i + 1) ?? return null;
        i = past_args(toks, i + 2);
        if (i < hi && is_punct(toks, i, "(")) {
            t = c.method_type(of, name);
            i = (close_of(toks, i) ?? return null) + 1;
        } else {
            t = c.field_type(of, name);
        }
    }
    return t;
}

// what the parenthesized expression toks[lo..hi] is: a chain, or one with *, &, try, copy or move
// before it
attach fn inner_type(this: lsp_here&, lo: usize, hi: usize) -> u32? {
    val c = this.c;
    val toks = this.toks;
    if (hi <= lo) {
        return null;
    }
    var word: str = "";
    match (toks.at(lo).tok) {
        .IDENT(n) => { word = n; },
        .PUNCT(p) => { word = p; },
        default => {},
    }
    if (word == "*" || word == "&" || word == "copy" || word == "move" || word == "try") {
        val t = this.inner_type(lo + 1, hi) ?? return null;
        val bare = c.t.ref_inner(t) ?? t;
        match (*c.t.get(bare)) {
            .PTR(x) => {
                if (word == "*") {
                    return x;
                }
            },
            .ERR_UNION(e, x) => {
                if (word == "try") {
                    return x;
                }
            },
            default => {},
        }
        return bare;
    }
    if ((chain_start(toks, hi - 1) ?? hi) != lo) {
        return null;
    }
    return this.chain_type(lo, hi);
}

// past the generic arguments at toks[i], when a call follows them
fn past_args(toks: std::vec<token>&, i: usize) -> usize {
    if (!is_punct(toks, i, "<")) {
        return i;
    }
    for (k) in i..toks.len {
        if (is_punct(toks, k, "(") && is_args_end(toks, k - 1) && (args_open(toks, k - 1) ?? k) == i) {
            return k;
        }
        if (is_punct(toks, k, ";") || is_punct(toks, k, "{")) {
            break;
        }
    }
    return i;
}

// the type written at t, resolved in env e; null when it can't be (and nothing recorded for it)
attach fn written_type(this: checker&, t: ty&, e: u32) -> u32? {
    val refs = this.lsp_refs.len;
    val r = this.resolve_type(t, e) catch |x| {
        this.lsp_refs.truncate(refs);
        return null;
    };
    this.lsp_refs.truncate(refs);
    return r;
}

// what fn d returns, called on a value of type recv when it's a method; null when that depends on
// more than the receiver
attach fn returns(this: checker&, d: u32, recv: u32?) -> u32? {
    val f = this.fn_decl_of(d) ?? return null;
    val gps = this.fn_generics(d);
    val ns = this.dl(d).ns;
    var binds = none_binds(gps.len);
    if (recv) {
        match (this.recv_of(d)) {
            .VAL(pat) => {
                val p = pat ?? return null;
                this.match_recv(p, recv, gps, &binds, ns);
            },
            default => {},
        }
    }
    if (f.ret) {
        return this.written_type(&f.ret, this.partial_env(ns, gps, &binds));
    }
    return null;
}

// the type of the global path names
attach fn global_type(this: checker&, path: str) -> u32? {
    match (this.lsp_resolve(path) ?? return null) {
        .DECLS(l) => {
            val g = this.global_c.get(*this.list(l).at(0)) ?? return null;
            return g.ty;
        },
        default => { return null; },
    }
}

// what an optional t holds; null when it's none. (A checked optional is used as what it holds)
attach fn held(this: checker&, t: u32) -> u32? {
    match (*this.t.get(t)) {
        .OPT(x) => { return x; },
        default => { return null; },
    }
}

// what method name returns, called on a t
attach fn method_type(this: checker&, t: u32, name: str) -> u32? {
    for (d) in this.named(&this.attached, name).items() {
        if (this.takes_this(d, t)) {
            return this.returns(d, t);
        }
    }
    return this.method_type(this.held(t) ?? return null, name);
}

// the type of field name of a t
attach fn field_type(this: checker&, t: u32, name: str) -> u32? {
    match (*this.t.get(t)) {
        .STRUCT(sid) => {
            val fs = this.struct_fields(sid, {}) catch |e| {
                return null;
            };
            for (f&) in fs.items() {
                if (f.name == name) {
                    return f.ty;
                }
            }
        },
        .TUPLE(ts&, names&) => {
            for (i) in 0..names.len {
                if ((*names.at(i) ?? "") == name) {
                    return *ts.at(i);
                }
            }
        },
        .OPT(x) => {
            if (name == "value") {
                return x;
            }
            return this.field_type(x, name);
        },
        default => {},
    }
    return null;
}

// what indexing a t gives
attach fn element(this: checker&, t: u32) -> u32? {
    match (*this.t.get(t)) {
        .ARRAY(x, n) => { return x; },
        .SLICE(x) => { return x; },
        .PTR(x) => { return x; },
        default => {},
    }
    for (d) in this.named(&this.attached, "operator[]").items() {
        if (this.takes_this(d, t)) {
            return this.returns(d, t);
        }
    }
    return null;
}

// ---------- completion and signature help ----------

// the fn around offset at of file; null when none is
attach fn lsp_fn_around(this: checker&, file: u32, at: usize) -> span? {
    var best: span? = null;
    for (i) in 0..this.decls.len {
        val d = this.dl(@cast<u32>(i));
        if (d.file != file || this.fn_decl_of(@cast<u32>(i)) == null) {
            continue;
        }
        val s = d.item.span;
        if (s.file == file && @cast<usize>(s.lo) <= at && at <= @cast<usize>(s.hi) && (best == null || s.hi - s.lo < (best ?? s).hi - (best ?? s).lo)) {
            best = s;
        }
    }
    return best;
}

// completion at the cursor: after `x.` or `x->`, x's fields and methods; after `a::`, what a
// declares; otherwise the locals, the program's names and the keywords (the editor filters by what's
// typed). Nothing in a comment, and in a string only what a {name} can be
attach fn complete(this: lsp_server&, params: std::json::value&) -> std::json::value {
    var out = std::json::array();
    val doc = this.find_doc(params) ?? return out;
    val text = doc.text.as_str();
    val at = lines_of(text).offset(params.get("position"));
    var before = text[0..at];
    var t = lex_typed(before);
    val inside = inside_at_end(before, &t);
    // (a > or a : asks because it can be the end of -> or ::)
    val typed = params.get("context").get("triggerCharacter").as_str() ?? "";
    if (inside == IN_COMMENT || (typed == ">" && !ends_with(before, "->")) || (typed == ":" && !ends_with(before, "::"))) {
        return out;
    }
    if (inside == IN_STRING) {
        var k = at;
        while (k > 0 && (is_word_byte(text[k - 1]) || text[k - 1] == '.')) {
            k -= 1;
        }
        if (k == 0 || text[k - 1] != '{' || (k > 1 && text[k - 2] == '{')) {
            return out;
        }
        before = text[k..at];
        t = lex_typed(before);
    }
    var i = before.len; // where the name being typed starts
    while (i > 0 && is_word_byte(before[i - 1])) {
        i -= 1;
    }
    if (i > 0 && before[i - 1] == '@' && (i < 2 || !is_word_byte(before[i - 2]))) {
        // every builtin and attribute (not after a word: a@b is text), with how it's written and what
        // it does (std's own attributes only in std)
        for (d&) in builtin_defs().items() {
            out.add(builtin_item(d, 3.0));
        }
        for (d&) in attr_defs().items() {
            if (!d.pkg || doc.key.as_str() == "std") {
                out.add(builtin_item(d, 10.0));
            }
        }
        return out;
    }
    if (doc.chk == null) {
        for (k) in KEYWORDS {
            out.add(lsp_item(k, 14.0, ""));
        }
        return out;
    }
    val c = &*doc.chk;
    // the tokens before the name
    val toks = &t.toks;
    while (toks.len > 0 && @cast<usize>(toks.at(toks.len - 1).span.hi) > i) {
        toks.pop();
    }
    while (toks.len > 0 && toks.at(toks.len - 1).span.hi == toks.at(toks.len - 1).span.lo) {
        toks.pop(); // (the end's)
    }
    val n = toks.len;
    val here = here_of(&*doc, toks, at);
    val arrow = n > 0 && is_punct(toks, n - 1, "->");
    if (n > 1 && (arrow || is_punct(toks, n - 1, "."))) {
        val lo = chain_start(toks, n - 2);
        if (lo) {
            var ty = here.chain_type(lo, n - 1) ?? return out;
            ty = c.t.ref_inner(ty) ?? ty;
            if (arrow) {
                ty = c.pointee(ty) ?? return out;
            }
            c.lsp_members(ty, doc.file, &out);
        }
        return out;
    }
    if (n > 0 && (arrow || is_punct(toks, n - 1, "."))) {
        return out;
    }
    if (n > 0 && is_punct(toks, n - 1, "::")) {
        c.lsp_path_members(path_before(toks, n - 1).as_str(), doc.file, &out);
        return out;
    }
    // the locals that can be named here, the nearest of each name
    var seen: std::map<str, bool> = {};
    for (l&) in c.lsp_locals.items() {
        if (seen.get(l.name) == null && here.sees(l)) {
            seen.put(l.name, true);
            val near = here.local(l.name);
            if (near) {
                out.add(lsp_item(l.name, 6.0, c.ty_name(near->ty).as_str()));
            }
        }
    }
    if (inside == IN_STRING) {
        return out;
    }
    c.lsp_ns_items(0, doc.file, &out);
    for (k) in KEYWORDS {
        out.add(lsp_item(k, 14.0, ""));
    }
    return out;
}

// the path (a::b, generic arguments left out) that ends before the :: toks[i]
fn path_before(toks: std::vec<token>&, i: usize) -> std::string {
    var path: std::string = {};
    var k = i;
    while (k > 0 && is_punct(toks, k, "::")) {
        if (is_args_end(toks, k - 1)) {
            k = args_open(toks, k - 1) ?? return path;
            if (k == 0) {
                return path;
            }
        }
        val n = name_tok(toks, k - 1) ?? return path;
        if (path.len() > 0) {
            path.insert(0, "::");
        }
        path.insert(0, n);
        if (k < 2) {
            break;
        }
        k -= 2;
    }
    return path;
}

// signature help inside a call's parentheses: the callee's declarations, and which argument the
// cursor is in
attach fn signature(this: lsp_server&, params: std::json::value&) -> std::json::value {
    val doc = this.checked_doc(params) ?? return std::json::value::NULL;
    val c = &*doc.chk;
    val at = lines_of(doc.text.as_str()).offset(params.get("position"));
    val before = doc.text.as_str()[0..at];
    val t = lex_typed(before);
    if (inside_at_end(before, &t) == IN_COMMENT) {
        return std::json::value::NULL;
    }
    val toks = &t.toks;
    // back to the ( the cursor is inside, counting the commas at its level
    var commas: usize = 0;
    var open: usize? = null;
    var k = toks.len;
    while (k > 0 && open == null) {
        k -= 1;
        val p = punct_of(&toks.at(k).tok) ?? continue;
        if (p == ")" || p == "]" || p == "}") {
            k = open_of(toks, k) ?? return std::json::value::NULL;
        } else if (is_args_end(toks, k)) {
            k = args_open(toks, k) ?? k; // f<A, B>(..): not its commas
        } else if (p == "(") {
            open = k;
        } else if (p == "[" || p == "{" || p == ";") {
            return std::json::value::NULL;
        } else if (p == ",") {
            commas += 1;
        }
    }
    // the callee before it: name, a::name, x.name or x->name, with generic arguments or not
    var end = open ?? return std::json::value::NULL;
    if (end > 0 && is_args_end(toks, end - 1)) {
        end = args_open(toks, end - 1) ?? return std::json::value::NULL;
    }
    if (end == 0) {
        return std::json::value::NULL;
    }
    val name = name_tok(toks, end - 1) ?? return std::json::value::NULL;
    if (end > 1) {
        match (toks.at(end - 2).tok) {
            .IDENT(kw) => {
                if (kw == "fn") {
                    return std::json::value::NULL; // its declaration, not a call
                }
            },
            default => {},
        }
    }
    var ds: std::vec<u32> = {};
    if (end > 2 && (is_punct(toks, end - 2, ".") || is_punct(toks, end - 2, "->"))) {
        commas += 1; // the receiver is `this`
        var recv: u32? = null;
        val lo = chain_start(toks, end - 3);
        if (lo) {
            recv = here_of(&*doc, toks, at).chain_type(lo, end - 2);
        }
        if (recv) {
            var of = c.t.ref_inner(recv) ?? recv;
            if (is_punct(toks, end - 2, "->")) {
                of = c.pointee(of) ?? of;
            }
            for (d) in c.named(&c.attached, name).items() {
                if (c.takes_this(d, of) || c.takes_this(d, c.held(of) ?? of)) {
                    put(&ds, d);
                }
            }
        } else {
            ds = c.named(&c.attached, name);
        }
    } else if (end > 2 && is_punct(toks, end - 2, "::")) {
        val head = path_before(toks, end - 2);
        ds = c.lsp_statics(head.as_str(), name);
        if (ds.len > 0) {
            commas += 1; // `static this` is the type
        } else {
            ds = c.lsp_callees(fmt2("{}::{}", copy head, S(name)).as_str());
        }
    } else {
        ds = c.lsp_callees(name);
    }
    var sigs = std::json::array();
    var active: usize? = null; // the first that takes this many arguments
    var arg: usize = 0;
    for (d) in ds.items() {
        val label = c.lsp_decl_text(d);
        if (!c.sees(d, doc.file) || label.len() == 0) {
            continue; // (an overload this file can't call)
        }
        val ps = param_labels(label.as_str());
        // a pack takes every argument from its own on (`args: Args&...`)
        val pack = ps.len() > 0 && ends_with(ps.at(ps.len() - 1).get("label").as_str() ?? "", "...");
        if (active == null && (commas < ps.len() || pack || (commas == 0 && ps.len() == 0))) {
            active = sigs.len();
            arg = commas;
            if (pack && arg >= ps.len()) {
                arg = ps.len() - 1;
            }
        }
        var sig = std::json::object();
        sig.set("label", std::json::string(label.as_str()));
        val about = c.decl_doc(d);
        if (about.len() > 0) {
            var doc_text = std::json::object();
            doc_text.set("kind", std::json::string("markdown"));
            doc_text.set("value", std::json::string(about.as_str()));
            sig.set("documentation", move doc_text);
        }
        sig.set("parameters", ps);
        sigs.add(move sig);
    }
    if (sigs.len() == 0) {
        return std::json::value::NULL;
    }
    var h = std::json::object();
    h.set("signatures", move sigs);
    h.set("activeSignature", std::json::number(@cast<f64>(active ?? 0)));
    if (active == null) {
        arg = commas; // more arguments than any takes: past the last
    }
    h.set("activeParameter", std::json::number(@cast<f64>(arg)));
    return h;
}

// the static fns named name of the type path names (`point::origin`)
attach fn lsp_statics(this: checker&, path: str, name: str) -> std::vec<u32> {
    var out: std::vec<u32> = {};
    if (path.len == 0) {
        return out;
    }
    val t = this.lsp_type_at(path) ?? return out;
    for (d) in this.named(&this.attached, name).items() {
        if (static_fits_lsp(this, d, t)) {
            put(&out, d);
        }
    }
    return out;
}

// the type path names (a generic one's first instance)
attach fn lsp_type_at(this: checker&, path: str) -> u32? {
    match (this.lsp_resolve(path) ?? return null) {
        .DECLS(l) => {
            for (d) in this.list(l).items() {
                val t = this.type_of_decl(d);
                if (t) {
                    return t;
                }
            }
        },
        default => {},
    }
    return null;
}

// a declaration's parameters, as ParameterInformation labels: the text between its first ( and
// the matching ), split at the commas at that level
fn param_labels(label: str) -> std::json::value {
    var out = std::json::array();
    var i: usize = 0;
    while (i < label.len && label[i] != '(') {
        i += 1;
    }
    var depth = 0;
    var start = i + 1;
    var j = i + 1;
    while (j < label.len) {
        val ch = label[j];
        if (ch == '(' || ch == '[' || ch == '{' || (ch == '<')) {
            depth += 1;
        } else if (ch == ']' || ch == '}' || (ch == '>' && label[j - 1] != '-')) {
            depth -= 1;
        } else if (ch == ')') {
            if (depth == 0) {
                break;
            }
            depth -= 1;
        } else if (ch == ',' && depth == 0) {
            add_param(&out, label[start..j]);
            start = j + 1;
        }
        j += 1;
    }
    if (j > start) {
        add_param(&out, label[start..j]);
    }
    return out;
}

fn add_param(out: std::json::value&, text: str) -> void {
    var a: usize = 0;
    var b = text.len;
    while (a < b && is_space(text[a])) {
        a += 1;
    }
    while (b > a && is_space(text[b - 1])) {
        b -= 1;
    }
    if (b > a) {
        var p = std::json::object();
        p.set("label", std::json::string(text[a..b]));
        out.add(move p);
    }
}

// ---------- what a type and a path have ----------

// completion items for a value of type t0: its fields and the methods that take it as this
attach fn lsp_members(this: checker&, t0: u32, file: u32, out: std::json::value&) -> void {
    val t = this.t.ref_inner(t0) ?? t0;
    val held = this.held(t);
    if (held) {
        out.add(lsp_item("value", 5.0, this.ty_name(held).as_str()));
        out.add(lsp_item("none", 5.0, "bool"));
        this.lsp_members(held, file, out);
        return;
    }
    match (*this.t.get(t)) {
        .STRUCT(sid) => {
            val fs = this.struct_fields(sid, {}) catch |e| {
                return;
            };
            for (f&) in fs.items() {
                if (this.field_seen(sid, f, { file: file })) {
                    out.add(lsp_item(f.name, 5.0, this.ty_name(f.ty).as_str()));
                }
            }
        },
        .TUPLE(ts&, names&) => {
            for (i) in 0..names.len {
                val n = *names.at(i) ?? continue;
                out.add(lsp_item(n, 5.0, this.ty_name(*ts.at(i)).as_str()));
            }
        },
        .STR => {
            out.add(lsp_item("len", 5.0, "usize"));
            out.add(lsp_item("ptr", 5.0, "u8*"));
        },
        .SLICE(x) => {
            out.add(lsp_item("len", 5.0, "usize"));
            out.add(lsp_item("ptr", 5.0, fmt("{}*", this.ty_name(x)).as_str()));
        },
        .ARRAY(x, n) => { out.add(lsp_item("len", 5.0, "usize")); },
        default => {},
    }
    var names: std::vec<str> = {};
    map_keys(&this.attached, &names);
    for (n) in names.items() {
        if (is_operator_fn(n)) {
            continue; // used as an operator, never called by name
        }
        for (d) in this.named(&this.attached, n).items() {
            if (this.takes_this(d, t) && this.sees(d, file)) {
                out.add(lsp_item(n, 2.0, this.lsp_decl_text(d).as_str()));
                break;
            }
        }
    }
}

// what path (a::b, from the root namespace) names
attach fn lsp_find(this: checker&, path: str) -> found? {
    var f: found? = null;
    var i: usize = 0;
    while (i < path.len) {
        var j = i;
        while (j < path.len && path[j] != ':') {
            j += 1;
        }
        val seg = path[i..j];
        if (i == 0) {
            f = this.lookup(0, seg);
        } else {
            match (f ?? return null) {
                .NS(n) => {
                    val child = this.ns(n).children.get(seg);
                    val l = this.ns(n).names.get(seg);
                    if (child) {
                        f = found::NS(*child);
                    } else if (l) {
                        f = found::DECLS(*l);
                    } else {
                        return null;
                    }
                },
                default => { return null; },
            }
        }
        i = j + 2;
    }
    return f;
}

// completion items for what path (a::b) names: a namespace's members (with those `use a::c;`
// makes reachable as a::name), or an enum's variants and a type's static fns
attach fn lsp_path_members(this: checker&, path: str, file: u32, out: std::json::value&) -> void {
    match (this.lsp_resolve(path) ?? return) {
        .NS(n) => { this.lsp_ns_items(n, file, out); },
        .DECLS(l) => {
            for (d) in this.list(l).items() {
                if (!this.sees(d, file)) {
                    continue;
                }
                match (this.item_of(d).kind) {
                    .ENUM(e&) => {
                        for (v&) in e.variants.items() {
                            out.add(lsp_item(v.name, 20.0, ""));
                        }
                    },
                    default => {},
                }
            }
            val t = this.lsp_type_at(path) ?? return;
            var names: std::vec<str> = {};
            map_keys(&this.attached, &names);
            for (n) in names.items() {
                for (d) in this.named(&this.attached, n).items() {
                    if (static_fits_lsp(this, d, t) && this.sees(d, file)) {
                        out.add(lsp_item(n, 3.0, this.lsp_decl_text(d).as_str()));
                        break;
                    }
                }
            }
            return;
        },
    }
    for (u) in this.ns(0).uses.items() {
        var prefix: std::string = {};
        var full: std::string = {};
        for (k) in 0..u.segs.len {
            if (k > 0) {
                full.append("::");
            }
            full.append(u.segs.at(k).name);
            if (k + 2 == u.segs.len) {
                prefix = copy full;
            }
        }
        if (prefix.as_str() == path) {
            match (this.lsp_find(full.as_str()) ?? continue) {
                .NS(n) => { this.lsp_ns_items(n, file, out); },
                default => {},
            }
        }
    }
}

// completion items for namespace n's names that file may use, and its child namespaces
attach fn lsp_ns_items(this: checker&, n: u32, file: u32, out: std::json::value&) -> void {
    var names: std::vec<str> = {};
    map_keys(&this.ns(n).names, &names);
    for (name) in names.items() {
        val l = this.ns(n).names.get(name) ?? continue;
        var d = *this.list(*l).at(0);
        match (this.recv_of(d)) {
            .NONE => {},
            default => { continue; }, // a method
        }
        // (the first overload file may use)
        var seen = false;
        for (x) in this.list(*l).items() {
            if (this.sees(x, file)) {
                d = x;
                seen = true;
                break;
            }
        }
        if (!seen) {
            continue;
        }
        var kind = 6.0; // variable
        var detail: std::string = {};
        match (this.item_of(d).kind) {
            .FN(f&) => {
                kind = 3.0;
                detail = this.lsp_decl_text(d);
            },
            .STRUCT(s&) => { kind = 22.0; },
            .ENUM(e&) => { kind = 13.0; },
            .TRAIT(a, b) => { kind = 8.0; },
            default => {},
        }
        out.add(lsp_item(name, kind, detail.as_str()));
    }
    var kids: std::vec<str> = {};
    map_keys(&this.ns(n).children, &kids);
    for (name) in kids.items() {
        out.add(lsp_item(name, 9.0, ""));
    }
}

// what path names, like lsp_find, or else through a `use a::c;` (a::name meaning a::c::name)
attach fn lsp_resolve(this: checker&, path: str) -> found? {
    val f = this.lsp_find(path);
    if (f != null) {
        return f;
    }
    var i = path.len;
    while (i > 0 && path[i - 1] != ':') {
        i -= 1;
    }
    if (i < 2) {
        return null;
    }
    val prefix = path[0..i - 2];
    for (u) in this.ns(0).uses.items() {
        if (u.segs.len < 2) {
            continue;
        }
        var full: std::string = {};
        var head: std::string = {}; // the use's path without its last name
        for (k) in 0..u.segs.len {
            if (k > 0) {
                full.append("::");
            }
            full.append(u.segs.at(k).name);
            if (k + 2 == u.segs.len) {
                head = copy full;
            }
        }
        if (head.as_str() != prefix) {
            continue;
        }
        full.append("::");
        full.append(path[i..path.len]);
        val g = this.lsp_find(full.as_str());
        if (g != null) {
            return g;
        }
    }
    return null;
}

// the fns a call of callee (a name, or a::b) could mean
attach fn lsp_callees(this: checker&, callee: str) -> std::vec<u32> {
    var out: std::vec<u32> = {};
    match (this.lsp_resolve(callee) ?? return {}) {
        .DECLS(l) => {
            for (d) in this.list(l).items() {
                match (this.recv_of(d)) {
                    .VAL(p) => { continue; }, // a method: called as x.name()
                    default => {},
                }
                if (this.fn_decl_of(d) != null) {
                    put(&out, d);
                }
            }
        },
        default => {},
    }
    return out;
}

// a builtin's or attribute's completion item: its name, how it's written, what it does
fn builtin_item(d: attr_def&, kind: f64) -> std::json::value {
    var o = lsp_item(d.name, kind, d.sig);
    o.set("documentation", std::json::string(d.doc));
    return o;
}

fn lsp_item(label: str, kind: f64, detail: str) -> std::json::value {
    var o = std::json::object();
    o.set("label", std::json::string(label));
    o.set("kind", std::json::number(kind));
    if (detail.len > 0) {
        o.set("detail", std::json::string(detail));
    }
    return o;
}
