// What the language server shows inline (lsp.volt is the server): semantic tokens (what each name
// is, so themes color types, generic parameters, traits, namespaces, methods, parameters, vals and
// enum variants by meaning), inlay hints, code lenses, document highlights, rename, folding ranges
// and quick fixes. Everything comes from what the checker recorded while checking the document
// (lsp_refs, lsp_locals), its AST and its tokens.

// ---------- semantic tokens ----------

// token types, in the legend's order (lsp_token_legend)
val LK_NAMESPACE: u8 = 0;
val LK_TYPE: u8 = 1;
val LK_STRUCT: u8 = 2;
val LK_ENUM: u8 = 3;
val LK_INTERFACE: u8 = 4; // a trait
val LK_TYPE_PARAM: u8 = 5;
val LK_PARAMETER: u8 = 6;
val LK_VARIABLE: u8 = 7;
val LK_PROPERTY: u8 = 8; // a field
val LK_ENUM_MEMBER: u8 = 9;
val LK_FUNCTION: u8 = 10;
val LK_METHOD: u8 = 11; // a fn that takes this
val LK_MACRO: u8 = 12;  // an @builtin

// token modifiers, as bits in the legend's order
val LM_DECLARATION: u32 = 1;
val LM_READONLY: u32 = 2;       // a val, a parameter without var
val LM_DEFAULT_LIBRARY: u32 = 4; // declared in std

fn lsp_token_legend() -> std::json::value {
    val type_names: str[13] = { "namespace", "type", "struct", "enum", "interface", "typeParameter", "parameter", "variable", "property", "enumMember", "function", "method", "macro" };
    val mod_names: str[3] = { "declaration", "readonly", "defaultLibrary" };
    var types = std::json::array();
    for (t) in type_names {
        types.add(std::json::string(t));
    }
    var mods = std::json::array();
    for (m) in mod_names {
        mods.add(std::json::string(m));
    }
    var l = std::json::object();
    l.set("tokenTypes", move types);
    l.set("tokenModifiers", move mods);
    return l;
}

fn local_kind(l: lsp_local&) -> u8 {
    if (l.param) {
        return LK_PARAMETER;
    }
    return LK_VARIABLE;
}

fn local_mods(l: lsp_local&) -> u32 {
    if (l.mutable) {
        return 0;
    }
    return LM_READONLY;
}

// variant idx of enum eid, named in span (`.VALUE`, `shape::VALUE(..)`, a pattern)
attach fn lsp_variant_use(this: checker&, eid: u32, idx: usize, span: span) -> void {
    val info = this.ei(eid);
    val name = *info.names.at(idx);
    val at = this.lsp_word(span, name, false) ?? return;
    var def = at;
    match (this.item_of(info.decl).kind) {
        .ENUM(e&) => {
            for (v&) in e.variants.items() {
                if (v.name == name) {
                    def = this.name_span(v.span, name);
                }
            }
        },
        default => {},
    }
    put(&this.lsp_refs, { at: at, def: def, label: fmt2("{}::{}", S(info.name), S(name)), kind: LK_ENUM_MEMBER });
}

// a generic type parameter, used in span (in this instance it's t)
attach fn lsp_tparam_use(this: checker&, name: str, span: span, t: u32) -> void {
    val at = this.lsp_word(span, name, false) ?? return;
    put(&this.lsp_refs, { at: at, def: at, label: fmt2("{} = {}", S(name), this.ty_name(t)), kind: LK_TYPE_PARAM });
}

// a namespace, written in span as a path's segment
attach fn lsp_ns_use(this: checker&, name: str, span: span) -> void {
    val at = this.lsp_word(span, name, false) ?? return;
    put(&this.lsp_refs, { at: at, def: at, label: fmt("namespace {}", S(name)), kind: LK_NAMESPACE });
}

// one token: where, what it is, its modifiers
struct sem_tok {
    lo: u32;
    hi: u32;
    kind: u8;
    mods: u32;
}

fn add_tok(out: std::vec<sem_tok>&, at: span?, kind: u8, mods: u32) -> void {
    if (at) {
        put(out, { lo: at.lo, hi: at.hi, kind: kind, mods: mods });
    }
}

// the name declared by a declaration that starts with keyword kw (`fn`, `struct`, ...) in s
fn decl_name(text: str, s: span, kw: str, name: str) -> span? {
    var from = s;
    val k = find_word(text, s, kw, false);
    if (k) {
        from.lo = k.hi;
    }
    return find_word(text, from, name, false);
}

// the declarations in items: their names, fields, variants, parameters and generic parameters, and
// what use paths name
attach fn decl_tokens(this: checker&, text: str, items: std::vec<item>&, in_attach: bool, out: std::vec<sem_tok>&) -> void {
    for (it&) in items.items() {
        for (g&) in it.generics.items() {
            add_tok(out, find_word(text, g.span, g.name, false), LK_TYPE_PARAM, LM_DECLARATION);
        }
        match (it.kind) {
            .FN(f&) => {
                var kind = LK_FUNCTION;
                for (p&) in f.params.items() {
                    if (p.name == "this") {
                        kind = LK_METHOD;
                    } else if (!p.is_static) {
                        var mods = LM_DECLARATION;
                        if (!p.mutable) {
                            mods = mods | LM_READONLY;
                        }
                        add_tok(out, find_word(text, p.span, p.name, false), LK_PARAMETER, mods);
                    }
                }
                if (in_attach) {
                    kind = LK_METHOD;
                }
                add_tok(out, decl_name(text, it.span, "fn", f.name), kind, LM_DECLARATION);
            },
            .STRUCT(s&) => {
                add_tok(out, decl_name(text, it.span, "struct", s.name), LK_STRUCT, LM_DECLARATION);
                for (f&) in s.fields.items() {
                    add_tok(out, find_word(text, f.span, f.name, false), LK_PROPERTY, LM_DECLARATION);
                }
            },
            .ENUM(e&) => {
                var kw = "enum";
                if (e.is_error) {
                    kw = "error";
                }
                add_tok(out, decl_name(text, it.span, kw, e.name), LK_ENUM, LM_DECLARATION);
                for (v&) in e.variants.items() {
                    add_tok(out, find_word(text, v.span, v.name, false), LK_ENUM_MEMBER, LM_DECLARATION);
                }
            },
            .TRAIT(n, fs&) => {
                add_tok(out, decl_name(text, it.span, "trait", n), LK_INTERFACE, LM_DECLARATION);
                this.decl_tokens(text, fs, true, out);
            },
            .ATTACH(a, b, fs&) => { this.decl_tokens(text, fs, true, out); },
            .NAMESPACE(path&, xs&) => {
                // a package's files are wrapped in a namespace that isn't written: only written names
                var from = it.span;
                val k = find_word(text, it.span, "namespace", false);
                if (k) {
                    from.lo = k.hi;
                    for (n&) in path.items() {
                        val w = find_word(text, from, *n, false);
                        add_tok(out, w, LK_NAMESPACE, LM_DECLARATION);
                        if (w) {
                            from.lo = w.hi;
                        }
                    }
                }
                this.decl_tokens(text, xs, false, out);
            },
            .USE(p&) => {
                // its namespaces, and what its last name is
                var path = S("");
                var from = p.span;
                for (i) in 0..p.segs.len {
                    val seg = p.segs.at(i).name;
                    if (i > 0) {
                        path.append("::");
                    }
                    path.append(seg);
                    val w = find_word(text, from, seg, false);
                    if (w) {
                        from.lo = w.hi;
                        var kind = LK_NAMESPACE;
                        if (i + 1 == p.segs.len) {
                            match (this.lsp_find(path.as_str()) ?? found::NS(0)) {
                                .DECLS(l) => { kind = this.decl_kind(*this.list(l).at(0)); },
                                default => {},
                            }
                        }
                        add_tok(out, w, kind, 0);
                    }
                }
            },
            .GLOBAL(l&) => {
                match (l.pat.kind) {
                    .BIND(n) => {
                        var mods = LM_DECLARATION;
                        if (!l.mutable) {
                            mods = mods | LM_READONLY;
                        }
                        add_tok(out, find_word(text, l.span, n, false), LK_VARIABLE, mods);
                    },
                    default => {},
                }
            },
            .ALIAS(n, t&) => { add_tok(out, find_word(text, it.span, n, false), LK_TYPE, LM_DECLARATION); },
            default => {},
        }
    }
}

// what kind of name declaration d is
attach fn decl_kind(this: checker&, d: u32) -> u8 {
    match (this.item_of(d).kind) {
        .STRUCT(s) => { return LK_STRUCT; },
        .ENUM(e) => { return LK_ENUM; },
        .TRAIT(n, fs) => { return LK_INTERFACE; },
        .GLOBAL(l) => { return LK_VARIABLE; },
        .ALIAS(n, t) => { return LK_TYPE; },
        default => { return LK_FUNCTION; },
    }
}

// the document a request names, when its last check is of its current text: what the checker
// recorded is where it says. Null when the text has changed since (it doesn't parse yet)
attach fn fresh_doc(this: lsp_server&, params: std::json::value&) -> lsp_doc* {
    val doc = this.checked_doc(params) ?? return null;
    if (doc->chk->files.at(@cast<usize>(doc->file)).text != doc->text.as_str()) {
        return null;
    }
    return doc;
}

// the answer when the document isn't fresh: none while it has never been checked; ContentModified
// when its check is of older text (the editor keeps what it has, adjusted to the edits)
attach fn not_fresh(this: lsp_server&, params: std::json::value&, none: std::json::value) -> std::json::value {
    if (this.checked_doc(params) == null) {
        return none;
    }
    return lsp_error(-32801.0, S("the document changed since it was last checked"));
}

// semanticTokens/full: every name in the document, by what it is
attach fn semantic_tokens(this: lsp_server&, params: std::json::value&) -> std::json::value {
    var r = std::json::object();
    r.set("data", std::json::array());
    val doc = this.fresh_doc(params) ?? return this.not_fresh(params, move r);
    val c = &*doc.chk;
    val src = &*doc.src;
    val text = c.files.at(@cast<usize>(doc.file)).text;
    var is_std: std::vec<bool> = {};
    for (i) in 0..c.files.len {
        put(&is_std, false);
    }
    for (u&) in src.units.items() {
        if (u.pkg != null && (u.pkg ?? "") == "std") {
            *is_std.at(@cast<usize>(u.file)) = true;
        }
    }
    var toks: std::vec<sem_tok> = {};
    // what the checker resolved (uses), then what's declared here, then the @builtins
    for (rf&) in c.lsp_refs.items() {
        if (rf.at.file == doc.file && rf.kind != 255) {
            var mods = rf.mods;
            if (@cast<usize>(rf.def.file) < is_std.len && *is_std.at(@cast<usize>(rf.def.file))) {
                mods = mods | LM_DEFAULT_LIBRARY;
            }
            put(&toks, { lo: rf.at.lo, hi: rf.at.hi, kind: rf.kind, mods: mods });
        }
    }
    for (l&) in c.lsp_locals.items() {
        // this is a keyword to the grammar, and stays one
        if (l.def.file == doc.file && l.def.hi > l.def.lo && l.name != "this") {
            put(&toks, { lo: l.def.lo, hi: l.def.hi, kind: local_kind(l), mods: local_mods(l) | LM_DECLARATION });
        }
    }
    c.decl_tokens(text, src.asts.at(@cast<usize>(doc.file)), false, &toks);
    for (t&) in src.toks.at(@cast<usize>(doc.file)).items() {
        match (t.tok) {
            .BUILTIN(n) => { put(&toks, { lo: t.span.lo, hi: t.span.hi, kind: LK_MACRO, mods: 0 }); },
            default => {},
        }
    }
    toks.items().sort_by(|| (a: sem_tok&, b: sem_tok&) -> i32 {
        if (a.lo < b.lo) {
            return -1;
        }
        if (a.lo > b.lo) {
            return 1;
        }
        return 0;
    });
    r.set("data", encode_tokens(text, &toks));
    return r;
}

// LSP's relative encoding: line and start (UTF-16) from the token before, length, type, modifiers.
// Overlapping tokens keep the first (a use the checker resolved wins over a guess)
fn encode_tokens(text: str, toks: std::vec<sem_tok>&) -> std::json::value {
    var data = std::json::array();
    var pos: usize = 0;
    var line: u32 = 0;
    var col: u32 = 0;
    var prev_line: u32 = 0;
    var prev_col: u32 = 0;
    var end: u32 = 0;
    for (t&) in toks.items() {
        if (t.lo < end || @cast<usize>(t.hi) > text.len) {
            continue;
        }
        while (pos < @cast<usize>(t.lo)) {
            if (text[pos] == '\n') {
                line += 1;
                col = 0;
            } else {
                col += @cast<u32>(utf16_units(text[pos]));
            }
            pos += 1;
        }
        var len: u32 = 0;
        var newline = false;
        for (i) in @cast<usize>(t.lo)..@cast<usize>(t.hi) {
            if (text[i] == '\n') {
                newline = true;
            }
            len += @cast<u32>(utf16_units(text[i]));
        }
        if (newline || len == 0) {
            continue; // a token is on one line
        }
        var dc = col;
        if (line == prev_line) {
            dc = col - prev_col;
        }
        data.add(std::json::number(@cast<f64>(line - prev_line)));
        data.add(std::json::number(@cast<f64>(dc)));
        data.add(std::json::number(@cast<f64>(len)));
        data.add(std::json::number(@cast<f64>(t.kind)));
        data.add(std::json::number(@cast<f64>(t.mods)));
        prev_line = line;
        prev_col = col;
        end = t.hi;
    }
    return data;
}

// ---------- inlay hints ----------

// an argument of a call, and the parameter it's for
struct lsp_arg {
    at: span;
    name: str;
}

// what initialize says about inlay hints: { "inlayHints": { "types": bool, "parameters": bool } }
attach fn read_options(this: lsp_server&, o: std::json::value&) -> void {
    val h = o.get("inlayHints");
    val t = h.get("types").as_bool();
    if (t != null) {
        this.hint_types = t ?? true;
    }
    val p = h.get("parameters").as_bool();
    if (p != null) {
        this.hint_params = p ?? true;
    }
    val b = h.get("closingBraces").as_bool();
    if (b != null) {
        this.hint_braces = b ?? true;
    }
}

// a type as a hint shows it (instance names already leave out args equal to their defaults)
fn hint_type(c: checker&, t: u32) -> std::string {
    return c.ty_name(t);
}

// whether a type is written right after a declared name (`x: i32`)
fn typed_after(text: str, at: usize) -> bool {
    var i = at;
    while (i < text.len && (text[i] == ' ' || text[i] == '\t')) {
        i += 1;
    }
    return i < text.len && text[i] == ':';
}

fn hint(lines: lsp_text&, at: usize, label: std::string, kind: f64, left: bool) -> std::json::value {
    var h = std::json::object();
    h.set("position", lines.position(at));
    h.set("label", std::json::string(label.as_str()));
    h.set("kind", std::json::number(kind));
    if (left) {
        h.set("paddingLeft", std::json::value::BOOL(true));
    } else {
        h.set("paddingRight", std::json::value::BOOL(true));
    }
    return h;
}

// the end of each declaration whose block spans CLOSING_LINES lines or more: `fn main` after its }
val CLOSING_LINES: usize = 25;

// (the ones between offsets from and to)
fn closing_hints(lines: lsp_text&, items: std::vec<item>&, from: usize, to: usize, out: std::json::value&) -> void {
    val text = lines.text;
    for (it&) in items.items() {
        var label: std::string = {};
        var kids: std::vec<item>* = null;
        match (it.kind) {
            .FN(f&) => { label = fmt("fn {}", S(f.name)); },
            .STRUCT(s&) => { label = fmt("struct {}", S(s.name)); },
            .ENUM(e&) => { label = fmt("enum {}", S(e.name)); },
            .TRAIT(n, fs&) => { label = fmt("trait {}", S(n)); },
            .ATTACH(a&, b&, fs&) => {
                label = S("attach");
                if (a.span.hi > a.span.lo) {
                    label = fmt("attach {}", S(text[@cast<usize>(a.span.lo)..@cast<usize>(a.span.hi)]));
                }
                label.append(fmt(" -> {}", S(text[@cast<usize>(b.span.lo)..@cast<usize>(b.span.hi)])).as_str());
                kids = fs;
            },
            .NAMESPACE(path&, xs&) => {
                // a package's files are wrapped in one that isn't written
                if (find_word(text, it.span, "namespace", false) != null && path.len > 0) {
                    label = fmt("namespace {}", S(*path.at(path.len - 1)));
                }
                kids = xs;
            },
            default => {},
        }
        val hi = @cast<usize>(it.span.hi);
        if (label.len() > 0 && hi >= from && hi <= to && hi > 0 && text[hi - 1] == '}') {
            if (lines.line_at(hi) - lines.line_at(@cast<usize>(it.span.lo)) + 1 >= CLOSING_LINES) {
                var h = std::json::object();
                h.set("position", lines.position(hi));
                h.set("label", std::json::string(label.as_str()));
                h.set("paddingLeft", std::json::value::BOOL(true));
                out.add(move h);
            }
        }
        if (kids) {
            closing_hints(lines, kids, from, to, out);
        }
    }
}

// inlayHint: a local's type where none is written (closure parameters included; not in a generic
// fn's body, where it's one instance's), the parameter each argument is for (unless the argument
// already says it), and what a long block closes; those in the range asked about
attach fn inlay_hints(this: lsp_server&, params: std::json::value&) -> std::json::value {
    var out = std::json::array();
    val doc = this.fresh_doc(params) ?? return this.not_fresh(params, move out);
    val c = &*doc.chk;
    val text = c.files.at(@cast<usize>(doc.file)).text;
    val lines = lines_of(text);
    var from: usize = 0;
    var to = text.len;
    if (params.has("range")) {
        from = lines.offset(params.get("range").get("start"));
        to = lines.offset(params.get("range").get("end"));
    }
    if (this.hint_types) {
        // this file's locals: each declaration once (a type per place; two types: no hint)
        var types: std::map<u32, u32> = {};
        var order: std::vec<usize> = {};
        for (i) in 0..c.lsp_locals.len {
            val l = c.lsp_locals.at(i);
            if (l.def.file != doc.file || @cast<usize>(l.def.hi) < from || @cast<usize>(l.def.hi) > to || l.generic || l.name == "this" || l.name == "_" || typed_after(text, @cast<usize>(l.def.hi))) {
                continue;
            }
            val have = types.get(l.def.lo);
            if (have) {
                if (*have != l.ty) {
                    *have = NO_HINT;
                }
            } else {
                types.put(l.def.lo, l.ty);
                put(&order, i);
            }
        }
        for (i&) in order.items() {
            val l = c.lsp_locals.at(*i);
            val t = *(types.get(l.def.lo) ?? continue);
            if (t != NO_HINT) {
                var label = S(": ");
                label.append(hint_type(c, t).as_str());
                out.add(hint(&lines, @cast<usize>(l.def.hi), move label, 1.0, false));
            }
        }
    }
    if (this.hint_params) {
        var seen: std::map<u32, bool> = {};
        for (a&) in c.lsp_args.items() {
            // one-letter names (a, b, x) say nothing the call doesn't
            if (a.at.file != doc.file || @cast<usize>(a.at.lo) < from || @cast<usize>(a.at.lo) > to || a.name.len < 2 || seen.contains(a.at.lo)) {
                continue;
            }
            seen.put(a.at.lo, true);
            // `f(name)`, `f(x.name)`, `f(&name)`: the argument says it already
            val arg = text[@cast<usize>(a.at.lo)..@cast<usize>(a.at.hi)];
            val ends = arg.len >= a.name.len && arg[arg.len - a.name.len..] == a.name && (arg.len == a.name.len || !is_word_byte(arg[arg.len - a.name.len - 1]));
            if (ends) {
                continue;
            }
            var label = S(a.name);
            label.push(':');
            out.add(hint(&lines, @cast<usize>(a.at.lo), move label, 2.0, true));
        }
    }
    if (this.hint_braces) {
        closing_hints(&lines, doc.src->asts.at(@cast<usize>(doc.file)), from, to, &out);
    }
    return out;
}

val NO_HINT: u32 = 4294967295;

// ---------- highlights and rename ----------

// what's declared where offset at is: a use's declaration, or a local declared there
fn def_at(c: checker&, file: u32, at: usize) -> span? {
    val r = ref_at(c, file, at);
    if (r) {
        return r->def;
    }
    for (l&) in c.lsp_locals.items() {
        if (contains(l.def, file, at)) {
            return l.def;
        }
    }
    return null;
}

// where def is used (each place once: a generic fn's instances record theirs again)
fn uses_of(c: checker&, def: span) -> std::vec<span> {
    var out: std::vec<span> = {};
    var seen: std::map<u64, bool> = {};
    for (x&) in c.lsp_refs.items() {
        if (same_span(x.def, def) && !same_span(x.at, def) && !seen.contains(place_key(x.at))) {
            seen.put(place_key(x.at), true);
            put(&out, x.at);
        }
    }
    return out;
}

// what tells a name's place from others': its file and where it starts
fn place_key(s: span) -> u64 {
    return @cast<u64>(s.file) << 32 | @cast<u64>(s.lo);
}

// documentHighlight: the name under the cursor, its declaration and uses in this document
attach fn highlights(this: lsp_server&, params: std::json::value&) -> std::json::value {
    var out = std::json::array();
    val s = this.spot(params) ?? return out;
    val def = def_at(s.c, s.doc.file, s.at) ?? return out;
    var spans = uses_of(s.c, def);
    if (is_name(s.c, def)) {
        put(&spans, def);
    }
    var places = this.places(s.c.files);
    for (x&) in spans.items() {
        if (x.file == s.doc.file) {
            var r = places.range(*x) ?? continue;
            var h = std::json::object();
            h.set("range", move r);
            out.add(move h);
        }
    }
    return out;
}

// the word at a byte offset
fn word_at(text: str, file: u32, at: usize) -> span {
    var lo = at;
    while (lo > 0 && is_word_byte(text[lo - 1])) {
        lo -= 1;
    }
    var hi = at;
    while (hi < text.len && is_word_byte(text[hi])) {
        hi += 1;
    }
    return { file: file, lo: @cast<u32>(lo), hi: @cast<u32>(hi) };
}

// whether a name can be renamed: it's declared in this program, or in std when the document is
// itself a std file (not made up: a namespace or a generic parameter's use is its own
// declaration). When not, why holds the reason.
attach fn renamable(this: lsp_server&, doc: lsp_doc&, c: checker&, at: usize, why: std::string&) -> span? {
    *why = S("this can't be renamed here");
    val def = def_at(c, doc.file, at) ?? return null;
    val r = ref_at(c, doc.file, at);
    if (r) {
        if (r->kind == LK_NAMESPACE || r->kind == LK_TYPE_PARAM) {
            return null;
        }
    }
    // what a C header declares has its `use` as its place, what a comptime fn made has that fn's
    val text = c.files.at(@cast<usize>(doc.file)).text;
    val w = word_at(text, doc.file, at);
    val name = text[@cast<usize>(w.lo)..@cast<usize>(w.hi)];
    if (is_keyword(name)) {
        return null;
    }
    if (!is_name(c, def)) {
        *why = fmt("'{}' isn't declared in Volt source: there's no declaration to rename", S(name));
        return null;
    }
    if (doc.key.as_str() != "std") {
        for (u&) in doc.src->units.items() {
            if (u.file == def.file && u.pkg != null && (u.pkg ?? "") == "std") {
                *why = fmt("'{}' is declared in std, which a program's rename doesn't edit", S(name));
                return null;
            }
        }
    }
    return def;
}

// prepareRename: the name under the cursor, when it can be renamed
attach fn prepare_rename(this: lsp_server&, params: std::json::value&) -> std::json::value {
    val doc = this.fresh_doc(params) ?? return std::json::value::NULL;
    val c = &*doc.chk;
    val text = c.files.at(@cast<usize>(doc.file)).text;
    val lines = lines_of(text);
    val at = lines.offset(params.get("position"));
    var why = S("");
    this.renamable(doc, c, at, &why) ?? return lsp_error(-32602.0, move why);
    val w = word_at(text, doc.file, at);
    var r = std::json::object();
    r.set("range", lines.range(w));
    r.set("placeholder", std::json::string(text[@cast<usize>(w.lo)..@cast<usize>(w.hi)]));
    return r;
}

// a file of doc's check whose text isn't what was checked any more (the editor's, for an open one):
// its name. Null when they all are
attach fn outdated(this: lsp_server&, doc: lsp_doc&) -> std::string? {
    for (f&) in doc.chk->files.items() {
        if (this.in_std(f.name)) {
            continue;
        }
        val d = this.doc_at(f.name);
        if (d) {
            if (d->text.as_str() != f.text) {
                return S(f.name);
            }
        } else {
            val now = std::fs::read_file(f.name) catch S("");
            if (now.as_str() != f.text) {
                return S(f.name);
            }
        }
    }
    return null;
}

// rename: the declaration and every use, in every file of the check
attach fn rename(this: lsp_server&, params: std::json::value&) -> std::json::value {
    // edits from an older check would land in the wrong places, or miss uses: one of the files as
    // they are now
    val i = this.doc_index(doc_uri(params)) ?? return lsp_error(-32602.0, S("the file isn't open"));
    if (this.docs.at(i).chk != null && this.outdated(this.docs.at(i)) != null) {
        this.check_program(i);
    }
    val doc = this.fresh_doc(params) ?? return lsp_error(-32602.0, S("the file has errors that stop it parsing: fix them, then rename"));
    val old_file = this.outdated(doc);
    if (old_file) {
        return lsp_error(-32602.0, fmt("{} has errors that stop it parsing: fix them, then rename", copy old_file));
    }
    val c = &*doc.chk;
    val name = params.get("newName").as_str() ?? "";
    var ok = name.len > 0 && !(name[0] >= '0' && name[0] <= '9') && !is_keyword(name);
    for (b) in name {
        ok = ok && is_word_byte(b);
    }
    if (!ok) {
        return lsp_error(-32602.0, fmt("'{}' isn't a name", S(name)));
    }
    var why = S("");
    val at = lines_of(doc.text.as_str()).offset(params.get("position"));
    val def = this.renamable(doc, c, at, &why) ?? return lsp_error(-32602.0, move why);
    val old = c.files.at(@cast<usize>(def.file)).text[@cast<usize>(def.lo)..@cast<usize>(def.hi)];
    // a member's uses in generic bodies nothing instantiates aren't indexed (lsp_generic_bodies)
    val r = ref_at(c, doc.file, at);
    if (r) {
        if ((r->kind == LK_PROPERTY || r->kind == LK_METHOD || r->kind == LK_ENUM_MEMBER) && c.lsp_member_names.get(old) != null) {
            var m = std::json::object();
            m.set("type", std::json::number(2.0));
            m.set("message", std::json::string(fmt("'{}' is also used as a member in generic bodies nothing instantiates: those uses need types to tell, so they aren't renamed", S(old)).as_str()));
            lsp_notify("window/showMessage", move m);
        }
    }
    var spans = uses_of(c, def);
    put(&spans, def);
    // per file: its URI and edits. (A use by another name, `use a::x as y`'s y, keeps it)
    var places = this.places(c.files);
    var changes = std::json::object();
    for (f) in 0..c.files.len {
        val text = c.files.at(f).text;
        var edits = std::json::array();
        for (s&) in spans.items() {
            if (@cast<usize>(s.file) != f || text[@cast<usize>(s.lo)..@cast<usize>(s.hi)] != old) {
                continue;
            }
            var e = std::json::object();
            e.set("range", places.of(s.file).lines.range(*s));
            e.set("newText", std::json::string(name));
            edits.add(move e);
        }
        if (edits.len() > 0) {
            changes.set(places.of(@cast<u32>(f)).uri.as_str(), move edits);
        }
    }
    var edit = std::json::object();
    edit.set("changes", move changes);
    return edit;
}

// an error response's body (inline_request sends it as the error)
fn lsp_error(code: f64, msg: std::string) -> std::json::value {
    var e = std::json::object();
    e.set("code", std::json::number(code));
    e.set("message", std::json::string(msg.as_str()));
    var r = std::json::object();
    r.set("__error", move e);
    return r;
}

// ---------- folding ----------

fn fold(out: std::json::value&, start: usize, end: usize, kind: str?) -> void {
    var f = std::json::object();
    f.set("startLine", std::json::number(@cast<f64>(start)));
    f.set("endLine", std::json::number(@cast<f64>(end)));
    if (kind) {
        f.set("kind", std::json::string(kind));
    }
    out.add(move f);
}

// foldingRange: braces that span lines (from the current text, while it doesn't parse too), runs
// of comment lines and of use lines
attach fn folding(this: lsp_server&, params: std::json::value&) -> std::json::value {
    var out = std::json::array();
    val doc = this.find_doc(params) ?? return out;
    val text = doc.text.as_str();
    val lines = lines_of(text);
    val typed = lex_typed(text);
    var open: std::vec<usize> = {};
    for (t&) in typed.toks.items() {
        match (t.tok) {
            .PUNCT(p) => {
                if (p == "{") {
                    put(&open, lines.line_at(@cast<usize>(t.span.lo)));
                } else if (p == "}" && open.len > 0) {
                    val from = open.pop() ?? 0;
                    val to = lines.line_at(@cast<usize>(t.span.lo));
                    if (to > from + 1) {
                        fold(&out, from, to - 1, null); // the closing brace stays in view
                    }
                }
            },
            default => {},
        }
    }
    // runs of lines that start with // or use
    var run_kind: str? = null;
    var run_start: usize = 0;
    for (l) in 0..lines.starts.len + 1 {
        var kind: str? = null;
        if (l < lines.starts.len) {
            var i = *lines.starts.at(l);
            while (i < text.len && (text[i] == ' ' || text[i] == '\t')) {
                i += 1;
            }
            if (i + 1 < text.len && text[i] == '/' && text[i + 1] == '/') {
                kind = "comment";
            } else if (i + 4 < text.len && text[i..i + 4] == "use " ) {
                kind = "imports";
            }
        }
        val same = kind != null && run_kind != null && (kind ?? "") == (run_kind ?? "");
        if (!same) {
            if (run_kind != null && l - run_start > 1) {
                fold(&out, run_start, l - 1, run_kind);
            }
            run_kind = kind;
            run_start = l;
        }
    }
    return out;
}

// ---------- types: what's attached to them ----------

// the text of span s, its whitespace runs as single spaces
attach fn span_text(this: checker&, s: span) -> std::string {
    var out: std::string = {};
    val text = this.files.at(@cast<usize>(s.file)).text;
    var space = false;
    for (i) in @cast<usize>(s.lo)..@cast<usize>(s.hi) {
        if (i >= text.len) {
            break;
        }
        if (is_space(text[i])) {
            space = out.len() > 0;
        } else {
            if (space) {
                out.push(' ');
                space = false;
            }
            out.push(text[i]);
        }
    }
    return out;
}

// the type declaration d made (its first instance, for a generic one); null when none was made
attach fn type_of_decl(this: checker&, d: u32) -> u32? {
    for (i) in 0..this.structs.len {
        val s = this.si(@cast<u32>(i));
        if (s.decl == d || s.family == d) {
            return this.t.intern(tyk::STRUCT(@cast<u32>(i)));
        }
    }
    for (i) in 0..this.enums.len {
        val e = this.ei(@cast<u32>(i));
        if (e.decl == d || e.family == d) {
            return this.t.intern(tyk::ENUM(@cast<u32>(i)));
        }
    }
    return null;
}

// a fn attached to a type, and the trait it's attached for (as its attach block writes it, generic
// arguments and all); "" for a plain attach fn
struct attached_fn {
    decl: u32;
    group: std::string;
}

// whether attached fn d takes any type (<T> attach fn eq(this: T&...), std's): it isn't a type's own
attach fn catch_all(this: checker&, d: u32) -> bool {
    val f = this.fn_decl_of(d) ?? return false;
    if (f.params.len == 0) {
        return false;
    }
    var t = &f.params.at(0).ty;
    if (*t == null) {
        return false;
    }
    var k = &t.value.kind;
    match (*k) {
        .REF(inner) => {
            match (inner.kind) {
                .PATH(p&) => {
                    if (p.is_single()) {
                        for (g&) in this.item_of(d).generics.items() {
                            if (g.name == p.segs.at(0).name) {
                                return true;
                            }
                        }
                    }
                },
                default => {},
            }
        },
        default => {},
    }
    return false;
}

// the fns attached to type t (a trait's first, then plain ones; each group by name)
attach fn attached_to(this: checker&, t: u32) -> std::vec<attached_fn> {
    var out: std::vec<attached_fn> = {};
    var names: std::vec<str> = {};
    map_keys(&this.attached, &names);
    for (n) in names.items() {
        for (d) in this.named(&this.attached, n).items() {
            if (this.catch_all(d) || !this.takes_this(d, t)) {
                continue;
            }
            var group: std::string = {};
            val parent = this.dl(d).parent;
            if (parent) {
                match (this.item_of(parent).kind) {
                    .ATTACH(tr&, target&, fs) => { group = this.span_text(tr.span); },
                    default => {},
                }
            }
            put(&out, { decl: d, group: move group });
        }
    }
    out.items().sort_by(|| (a: attached_fn&, b: attached_fn&) -> i32 {
        if (a.group.len() > 0 && b.group.len() == 0) {
            return -1;
        }
        if (a.group.len() == 0 && b.group.len() > 0) {
            return 1;
        }
        val g = a.group.as_str().cmp(b.group.as_str());
        if (g != 0) {
            return g;
        }
        return 0;
    });
    return out;
}

// the attach blocks that attach trait d (their target types, as written)
attach fn attachers(this: checker&, d: u32) -> std::vec<u32> {
    var out: std::vec<u32> = {};
    for (b&) in this.attach_blocks.items() {
        match (this.item_of(*b).kind) {
            .ATTACH(tr&, target&, fs) => {
                val bt = this.block_trait(*b);
                if (bt != null && (bt ?? return out).decl == d) {
                    put(&out, *b);
                }
            },
            default => {},
        }
    }
    return out;
}

// each field's size, and its offset in place of an alignment, laid out as layout() does; null when
// a field has no layout
attach fn field_offsets(this: checker&, sid: u32, span: span) -> std::vec<lay>? {
    val fs = this.struct_fields(sid, span) catch |x| {
        return null;
    };
    var out: std::vec<lay> = {};
    var at: u64 = 0;
    for (f&) in fs.items() {
        val l = this.layout_opt(f.ty, span) ?? return null;
        at = (at + l.align - 1) / l.align * l.align;
        put(&out, { size: l.size, align: at });
        at += l.size;
    }
    return out;
}

// `<T: type, n: usize>`: a declaration's generic parameters, as written ("" when it has none)
attach fn generics_label(this: checker&, it: item&) -> std::string {
    var out: std::string = {};
    for (i) in 0..it.generics.len {
        if (i == 0) {
            out.push('<');
        } else {
            out.append(", ");
        }
        out.append(this.span_text(it.generics.at(i).span).as_str());
    }
    if (out.len() > 0) {
        out.push('>');
    }
    return out;
}

// `// size 16, align 8` and a newline, for a type with a layout ("" for one without: a generic
// parameter, a C struct only C lays out)
attach fn size_note(this: checker&, t: u32) -> std::string {
    val l = this.layout_opt(t, { file: 0, lo: 0, hi: 0 }) ?? return {};
    return fmt2("// size {}, align {}\n", unum(l.size), unum(l.align));
}

// a declaration's doc comment: the `//` lines directly above it ("" for none, one not in a file, or
// a C header's)
attach fn decl_doc(this: checker&, d: u32) -> std::string {
    // a C header's items have their `use` as their place: the comment above it isn't theirs
    for (e) in this.c_imports.iter() {
        if (*e.value == d) {
            return {};
        }
    }
    val sp = this.item_of(d).span;
    if (@cast<usize>(sp.file) >= this.files.len) {
        return {};
    }
    return doc_above(this.files.at(@cast<usize>(sp.file)).text, @cast<usize>(sp.lo));
}

// what hover shows for a type: its declaration (fields, variants) and every fn attached to it,
// grouped by the trait it's attached for; for a trait, its fns and the types that attach it
attach fn type_hover(this: checker&, d: u32) -> std::string {
    var out: std::string = {};
    val it = this.item_of(d);
    match (it.kind) {
        .STRUCT(s&) => {
            // a non-generic struct's layout, as clangd shows C's: size and alignment, each field's
            // offset and size, and the padding between
            var offs: std::vec<lay> = {};
            var whole: lay? = null;
            if (it.generics.len == 0) {
                val t = this.type_of_decl(d);
                if (t) {
                    match (*this.t.get(t)) {
                        .STRUCT(sid) => {
                            val got = this.field_offsets(sid, it.span);
                            if (got) {
                                if (got.len == s.fields.len) {
                                    offs = copy got;
                                    whole = this.layout_opt(t, it.span);
                                }
                            }
                        },
                        default => {},
                    }
                }
            }
            if (whole) {
                out.append(fmt2("// size {}, align {}\n", unum(whole.size), unum(whole.align)).as_str());
            }
            out.append(fmt2("struct {}{} {{", S(s.name), this.generics_label(it)).as_str());
            var end: u64 = 0;
            for (i) in 0..s.fields.len {
                val f = s.fields.at(i);
                if (whole) {
                    // (offs: each field's size, and its offset in place of an alignment)
                    val o = offs.at(i);
                    if (o.align > end) {
                        out.append(fmt("\n    // {} bytes padding", unum(o.align - end)).as_str());
                    }
                    out.append(fmt4("\n    {}: {}; // offset {}, size {}", S(f.name), this.span_text(f.ty.span), unum(o.align), unum(o.size)).as_str());
                    end = o.align + o.size;
                } else {
                    out.append(fmt2("\n    {}: {};", S(f.name), this.span_text(f.ty.span)).as_str());
                }
            }
            if (whole) {
                if (whole.size > end) {
                    out.append(fmt("\n    // {} bytes padding", unum(whole.size - end)).as_str());
                }
            }
            out.append("\n}");
        },
        .ENUM(e&) => {
            var kw = "enum";
            if (e.is_error) {
                kw = "error";
            }
            if (it.generics.len == 0) {
                val t = this.type_of_decl(d);
                if (t) {
                    out.append(this.size_note(t).as_str());
                }
            }
            out.append(fmt3("{} {}{} {{", S(kw), S(e.name), this.generics_label(it)).as_str());
            for (v&) in e.variants.items() {
                out.append("\n    ");
                out.append(v.name);
                if (v.payload) {
                    out.append(fmt(": {}", this.span_text(v.payload.span)).as_str());
                }
                out.push(',');
            }
            out.append("\n}");
        },
        .TRAIT(n, fs&) => {
            out.append(fmt("trait {} {{", S(n)).as_str());
            for (f&) in fs.items() {
                var sig = this.span_text(f.span);
                if (sig.len() > 0 && sig.as_str()[sig.len() - 1] == ';') {
                    sig.bytes.pop();
                }
                out.append(fmt("\n    {};", move sig).as_str());
            }
            out.append("\n}");
            val bs = this.attachers(d);
            if (bs.len > 0) {
                out.append("\n// attached by");
                for (b&) in bs.items() {
                    match (this.item_of(*b).kind) {
                        .ATTACH(tr&, target&, x) => { out.append(fmt("\n{}", this.span_text(target.span)).as_str()); },
                        default => {},
                    }
                }
            }
            return out;
        },
        default => { return this.lsp_type_label(d, ""); },
    }
    val t = this.type_of_decl(d) ?? return out;
    var group: std::string = {};
    var started = false;
    for (a&) in this.attached_to(t).items() {
        if (!started || group.as_str() != a.group.as_str()) {
            started = true;
            if (a.group.len() > 0) {
                out.append(fmt("\n// {}", copy a.group).as_str());
            } else {
                out.append("\n// attached");
            }
            group = copy a.group;
        }
        out.push('\n');
        out.append(this.lsp_decl_text(a.decl).as_str());
    }
    return out;
}

// ---------- code lenses ----------

// what the lenses of one document need of its check, looked up once for all of them
struct lsp_lenses {
    doc: lsp_doc&;
    c: checker&;
    lines: lsp_text;
    places: lsp_places;
    decls: std::map<u64, u32> = {};             // the declarations in it, by where they start...
    uses: std::map<u64, std::vec<span>> = {};   // ...and the uses of its names, likewise
    attached: std::vec<u32> = {};               // every fn that takes a value of some type
}

// the declaration whose item is at s
attach fn decl_at(this: lsp_lenses&, s: span) -> u32? {
    val d = this.decls.get(place_key(s)) ?? return null;
    return *d;
}

// a lens at name: title, and the command that shows locs (volt.showLocations: the extension's)
attach fn lens(this: lsp_lenses&, name: span, title: std::string, locs: std::json::value) -> std::json::value {
    var args = std::json::array();
    args.add(std::json::string(this.doc.uri.as_str()));
    args.add(this.lines.position(@cast<usize>(name.lo)));
    args.add(move locs);
    var cmd = std::json::object();
    cmd.set("title", std::json::string(title.as_str()));
    cmd.set("command", std::json::string("volt.showLocations"));
    cmd.set("arguments", move args);
    var l = std::json::object();
    l.set("range", this.lines.range(name));
    l.set("command", move cmd);
    return l;
}

fn plural(n: usize, one: str, many: str) -> std::string {
    if (n == 1) {
        return fmt("1 {}", S(one));
    }
    return fmt2("{} {}", unum(@cast<u64>(n)), S(many));
}

// the lenses for items: references above fns, what's attached above types (and the traits), the
// types that attach a trait, and Run above main
attach fn add(this: lsp_lenses&, items: std::vec<item>&, in_attach: bool, out: std::json::value&) -> void {
    val text = this.lines.text;
    for (it&) in items.items() {
        match (it.kind) {
            .FN(f&) => {
                val name = decl_name(text, it.span, "fn", f.name) ?? continue;
                if (f.name == "main" && !in_attach) {
                    var args = std::json::array();
                    args.add(std::json::string(this.doc.uri.as_str()));
                    var cmd = std::json::object();
                    cmd.set("title", std::json::string("\u{25b6} Run"));
                    cmd.set("command", std::json::string("volt.run"));
                    cmd.set("arguments", move args);
                    var l = std::json::object();
                    l.set("range", this.lines.range(name));
                    l.set("command", move cmd);
                    out.add(move l);
                    continue;
                }
                var locs = std::json::array();
                var n: usize = 0;
                val uses = this.uses.get(place_key(name));
                if (uses) {
                    n = uses.len;
                    for (u&) in uses.items() {
                        var at = this.places.location(*u) ?? continue;
                        locs.add(move at);
                    }
                }
                out.add(this.lens(name, plural(n, "reference", "references"), move locs));
            },
            .STRUCT(s&) => { this.add_type(it, decl_name(text, it.span, "struct", s.name), out); },
            .ENUM(e&) => {
                var kw = "enum";
                if (e.is_error) {
                    kw = "error";
                }
                this.add_type(it, decl_name(text, it.span, kw, e.name), out);
            },
            .TRAIT(n, fs&) => {
                val name = decl_name(text, it.span, "trait", n) ?? continue;
                val d = this.decl_at(it.span) ?? continue;
                var locs = std::json::array();
                val bs = this.c.attachers(d);
                for (b&) in bs.items() {
                    var at = this.places.location(this.c.item_of(*b).span) ?? continue;
                    locs.add(move at);
                }
                out.add(this.lens(name, plural(bs.len, "type attaches it", "types attach it"), move locs));
            },
            .ATTACH(a, b, fs&) => { this.add(fs, true, out); },
            .NAMESPACE(p, xs&) => { this.add(xs, false, out); },
            default => {},
        }
    }
}

// above a type: how many fns are attached to it, and for which traits
attach fn add_type(this: lsp_lenses&, it: item&, name: span?, out: std::json::value&) -> void {
    val c = this.c;
    val at = name ?? return;
    val d = this.decl_at(it.span) ?? return;
    val t = c.type_of_decl(d) ?? return;
    var locs = std::json::array();
    var traits: std::vec<std::string> = {};
    val fns = c.attached_to(t);
    for (a&) in fns.items() {
        val sp = c.item_of(a.decl).span;
        val f = c.fn_decl_of(a.decl);
        var where_ = sp;
        if (f) {
            where_ = c.name_span(sp, f.name);
        }
        val loc = this.places.location(where_);
        if (loc) {
            locs.add(copy loc);
        }
        if (a.group.len() > 0) {
            var have = false;
            for (x&) in traits.items() {
                if (x.as_str() == a.group.as_str()) {
                    have = true;
                }
            }
            if (!have) {
                put(&traits, copy a.group);
            }
        }
    }
    var title = plural(fns.len, "attached fn", "attached fns");
    if (traits.len > 0) {
        title.append(" \u{b7} ");
        for (i) in 0..traits.len {
            if (i > 0) {
                title.append(", ");
            }
            title.append(traits.at(i).as_str());
        }
    }
    out.add(this.lens(at, move title, move locs));
}

attach fn code_lenses(this: lsp_server&, params: std::json::value&) -> std::json::value {
    var out = std::json::array();
    val doc = this.fresh_doc(params) ?? return this.not_fresh(params, move out);
    val c = &*doc.chk;
    var l: lsp_lenses = { doc: &*doc, c: c, lines: lines_of(doc.text.as_str()), places: this.places(c.files) };
    for (i) in 0..c.decls.len {
        val s = c.decls.at(i).item.span;
        if (s.file == doc.file && s.hi > s.lo) {
            l.decls.put(place_key(s), @cast<u32>(i));
        }
    }
    var seen: std::map<u64, std::map<u64, bool>> = {}; // each name's uses had so far
    for (r&) in c.lsp_refs.items() {
        if (r.def.file != doc.file || (r.kind != LK_FUNCTION && r.kind != LK_METHOD) || same_span(r.at, r.def)) {
            continue;
        }
        val name = place_key(r.def);
        if (!seen.contains(name)) {
            seen.put(name, {});
        }
        val had = seen.get(name) ?? continue;
        if (had->contains(place_key(r.at))) {
            continue;
        }
        had->put(place_key(r.at), true);
        val have = l.uses.get(name);
        if (have) {
            put(have, r.at);
        } else {
            var v: std::vec<span> = {};
            put(&v, r.at);
            l.uses.put(name, move v);
        }
    }
    l.add(doc.src->asts.at(@cast<usize>(doc.file)), false, &out);
    return out;
}

// ---------- quick fixes ----------

// e, with a quick fix: replace at with text
fn with_fix(e: compile_error, title: std::string, at: span, text: std::string) -> compile_error {
    var r = move e;
    match (r) {
        .AT(d&) => { put(&d.fixes, { title: move title, span: at, text: move text }); },
    }
    return r;
}

// the local a name at offset at of file means: the last one declared before it in its fn
attach fn lsp_local_named(this: checker&, file: u32, name: str, at: usize) -> lsp_local* {
    val around = this.lsp_fn_around(file, at) ?? return null;
    var best: lsp_local* = null;
    for (l&) in this.lsp_locals.items() {
        if (l.def.file == file && l.name == name && l.def.lo >= around.lo && l.def.hi <= around.hi && @cast<usize>(l.def.lo) <= at) {
            if (best == null || l.def.lo >= best->def.lo) {
                best = l;
            }
        }
    }
    return best;
}

// e about local name (named at at), with the fix that declares it var: its val becomes var, or a
// parameter gets var in front (the language server only: it knows where locals are declared)
attach fn var_fix(this: checker&, e: compile_error, name: str, at: span) -> compile_error {
    if (!this.opts.lsp) {
        return e;
    }
    val l = this.lsp_local_named(at.file, name, @cast<usize>(at.lo)) ?? return e;
    val text = this.files.at(@cast<usize>(l.def.file)).text;
    var i = @cast<usize>(l.def.lo);
    while (i > 0 && (text[i - 1] == ' ' || text[i - 1] == '\t')) {
        i -= 1;
    }
    val title = fmt("declare '{}' with var", S(name));
    if (i >= 3 && text[i - 3..i] == "val" && (i == 3 || !is_word_byte(text[i - 4]))) {
        return with_fix(e, title, { file: l.def.file, lo: @cast<u32>(i - 3), hi: @cast<u32>(i) }, S("var"));
    }
    if (l.param) {
        return with_fix(e, title, { file: l.def.file, lo: l.def.lo, hi: l.def.lo }, S("var "));
    }
    return e;
}

// e about statement e0 that computes a value and drops it: `place + 1` gets `+=`, `place == x`
// gets `=` (the operator between the operands)
attach fn op_fix(this: checker&, e: compile_error, e0: expr&) -> compile_error {
    if (!this.opts.lsp) {
        return e;
    }
    match (e0.kind) {
        .BINARY(op, a, b) => {
            val text = this.files.at(@cast<usize>(e0.span.file)).text;
            val sym = binop_text(op);
            var meant = S(sym);
            if (op == binop::EQ) {
                meant = S("=");
            } else {
                meant.push('=');
            }
            var i = @cast<usize>(a.span.hi);
            while (i + sym.len <= @cast<usize>(b.span.lo)) {
                if (text[i..i + sym.len] == sym) {
                    val title = fmt2("change {} to {}", S(sym), copy meant);
                    return with_fix(e, title, { file: e0.span.file, lo: @cast<u32>(i), hi: @cast<u32>(i + sym.len) }, move meant);
                }
                i += 1;
            }
        },
        default => {},
    }
    return e;
}

// a diagnostic's fixes, as the data publishDiagnostics carries (and codeAction gets back)
fn fixes_json(places: lsp_places&, d: diag&) -> std::json::value {
    var out = std::json::array();
    for (f&) in d.fixes.items() {
        val loc = places.location(f.span) ?? continue;
        var o = std::json::object();
        o.set("title", std::json::string(f.title.as_str()));
        o.set("newText", std::json::string(f.text.as_str()));
        o.set("uri", copy *loc.get("uri"));
        o.set("range", copy *loc.get("range"));
        out.add(move o);
    }
    return out;
}

// codeAction: the quick fixes the diagnostics in the request carry
attach fn code_actions(this: lsp_server&, params: std::json::value&) -> std::json::value {
    var out = std::json::array();
    // the fixes' places are the last check's: only while the text is still that
    this.fresh_doc(params) ?? return out;
    val ds = params.get("context").get("diagnostics");
    for (i) in 0..ds.len() {
        val d = ds.at(i);
        val fs = d.get("data").get("fixes");
        for (j) in 0..fs.len() {
            val f = fs.at(j);
            var edit = std::json::object();
            edit.set("range", copy *f.get("range"));
            edit.set("newText", copy *f.get("newText"));
            var edits = std::json::array();
            edits.add(move edit);
            var changes = std::json::object();
            changes.set(f.get("uri").as_str() ?? "", move edits);
            var we = std::json::object();
            we.set("changes", move changes);
            var diags = std::json::array();
            diags.add(copy *d);
            var a = std::json::object();
            a.set("title", copy *f.get("title"));
            a.set("kind", std::json::string("quickfix"));
            a.set("diagnostics", move diags);
            a.set("isPreferred", std::json::value::BOOL(true));
            a.set("edit", move we);
            out.add(move a);
        }
    }
    return out;
}

// ---------- the requests ----------

fn lsp_inline_capabilities(caps: std::json::value&) -> void {
    var st = std::json::object();
    st.set("legend", lsp_token_legend());
    st.set("full", std::json::value::BOOL(true));
    caps.set("semanticTokensProvider", move st);
    caps.set("inlayHintProvider", std::json::value::BOOL(true));
    caps.set("documentHighlightProvider", std::json::value::BOOL(true));
    var rn = std::json::object();
    rn.set("prepareProvider", std::json::value::BOOL(true));
    caps.set("renameProvider", move rn);
    caps.set("foldingRangeProvider", std::json::value::BOOL(true));
    caps.set("codeLensProvider", std::json::object());
    var ca = std::json::object();
    var kinds = std::json::array();
    kinds.add(std::json::string("quickfix"));
    ca.set("codeActionKinds", move kinds);
    caps.set("codeActionProvider", move ca);
}

// a result, or the error lsp_error made
fn inline_reply(id: std::json::value&, r: std::json::value) -> void {
    val e = r.get("__error");
    if (e.is_null()) {
        lsp_reply(id, move r);
        return;
    }
    var m = std::json::object();
    m.set("jsonrpc", std::json::string("2.0"));
    m.set("id", copy *id);
    m.set("error", copy *e);
    lsp_send(&m);
}

// answer one of the requests this file serves; false when method isn't one
attach fn inline_request(this: lsp_server&, method: str, id: std::json::value&, params: std::json::value&) -> bool {
    if (method == "textDocument/semanticTokens/full") {
        inline_reply(id, this.semantic_tokens(params));
        return true;
    }
    if (method == "textDocument/inlayHint") {
        inline_reply(id, this.inlay_hints(params));
        return true;
    }
    if (method == "textDocument/documentHighlight") {
        lsp_reply(id, this.highlights(params));
        return true;
    }
    if (method == "textDocument/prepareRename") {
        inline_reply(id, this.prepare_rename(params));
        return true;
    }
    if (method == "textDocument/rename") {
        inline_reply(id, this.rename(params));
        return true;
    }
    if (method == "textDocument/codeLens") {
        inline_reply(id, this.code_lenses(params));
        return true;
    }
    if (method == "textDocument/codeAction") {
        lsp_reply(id, this.code_actions(params));
        return true;
    }
    if (method == "textDocument/foldingRange") {
        lsp_reply(id, this.folding(params));
        return true;
    }
    return false;
}
