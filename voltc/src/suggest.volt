// "Did you mean" help for misspelled names: the candidates a name could have meant (locals, generic
// params, names in the enclosing namespaces, a namespace's members, a struct's fields) and the
// closest one by edit distance. A port of bootstrap/check/suggest.rs that picks the same one.
use std::mem;

// edits (insert, delete, replace, swap two neighbours) to turn a into b
fn distance(a: str, b: str) -> usize {
    val w = b.len + 1;
    var d: std::vec<usize> = {};
    for (k) in 0..(a.len + 1) * w {
        put(&d, 0);
    }
    for (i) in 0..a.len + 1 {
        *d.at(i * w) = i;
    }
    for (j) in 0..b.len + 1 {
        *d.at(j) = j;
    }
    for (i) in 1..a.len + 1 {
        for (j) in 1..b.len + 1 {
            var cost: usize = 1;
            if (a[i - 1] == b[j - 1]) {
                cost = 0;
            }
            var v = *d.at((i - 1) * w + j) + 1;
            val ins = *d.at(i * w + j - 1) + 1;
            if (ins < v) {
                v = ins;
            }
            val sub = *d.at((i - 1) * w + j - 1) + cost;
            if (sub < v) {
                v = sub;
            }
            if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) {
                val swap = *d.at((i - 2) * w + j - 2) + 1;
                if (swap < v) {
                    v = swap;
                }
            }
            *d.at(i * w + j) = v;
        }
    }
    return *d.at(a.len * w + b.len);
}

// the candidate closest to name, if it's close enough to be a likely typo (a third of the name's
// length, at least 1); ties go to the alphabetically first
fn closest(name: str, cands: std::vec<str>&) -> str? {
    var chars: usize = 0;
    for (c) in name {
        if ((c & 0xC0) != 0x80) {
            chars += 1;
        }
    }
    if (chars < 3) {
        chars = 3;
    }
    val limit = chars / 3;
    var best: str? = null;
    var best_d: usize = 0;
    for (cp&) in cands.items() {
        val c = *cp;
        // (a name longer or shorter by more than the limit is further away than it: checked first, as
        // the checker also asks what a name is by failing to find it as something else, thousands of
        // times in a large program)
        if (c.len > name.len + limit || name.len > c.len + limit) {
            continue;
        }
        if (c == name || (c.len > 0 && c[0] == '@')) {
            continue;
        }
        val d = distance(name, c);
        if (d > limit) {
            continue;
        }
        if (best == null || d < best_d || (d == best_d && str_less(c, best ?? ""))) {
            best = c;
            best_d = d;
        }
    }
    return best;
}

// the keys of a map (in no particular order, a hash's: deterministic, but arbitrary among equals)
<V: type>
fn map_keys(m: std::map<str, V>&, out: std::vec<str>&) -> void {
    for (e) in m.iter() {
        put(out, *e.key);
    }
}

// every name declared in namespace n: its items and child namespaces
attach fn ns_names(this: checker&, n: u32, out: std::vec<str>&) -> void {
    map_keys(&this.ns(n).names, out);
    map_keys(&this.ns(n).children, out);
}

// what the unresolved part of path p could have meant, seen from namespace ns: for a lone name, the
// locals and generic params in scope and every name in the enclosing namespaces; for a::b, the
// members of a (and of what `use a::...` imports)
attach fn path_candidates(this: checker&, ns: u32, p: path&, locals: bool) -> std::vec<str> {
    var out: std::vec<str> = {};
    if (p.segs.len == 1 || this.lookup(ns, p.segs.at(0).name) == null) {
        if (locals && p.segs.len == 1) {
            for (s&) in this.cx.scopes.items() {
                map_keys(&s.vars, &out);
            }
            for (g&) in this.env_at(this.cx.env).generics.items() {
                put(&out, g.name);
            }
        }
        var cur: u32? = ns;
        while (cur) {
            val n = cur;
            this.ns_names(n, &out);
            cur = this.ns(n).parent;
        }
        return out;
    }
    var prefix: path = { segs: {}, span: p.span };
    for (i) in 0..p.segs.len - 1 {
        put(&prefix.segs, copy *p.segs.at(i));
    }
    val pf = this.lookup_path_ns(ns, &prefix);
    if (pf) {
        match (pf) {
            .NS(n) => { this.ns_names(n, &out); },
            default => {},
        }
    }
    if (p.segs.len == 2) {
        // `use a::b::c;` makes c's members reachable as a::name
        var cur: u32? = ns;
        while (cur) {
            val n = cur;
            for (up&) in this.ns(n).uses.items() {
                val u = *up;
                if (u.segs.at(0).name != p.segs.at(0).name) {
                    continue;
                }
                val target = this.use_target(u, u.segs.len);
                if (target) {
                    match (target) {
                        .NS(m) => { this.ns_names(m, &out); },
                        default => { put(&out, u.last()); },
                    }
                }
            }
            cur = this.ns(n).parent;
        }
    }
    return out;
}

// the primitive type names, for `unknown type` help
val PRIMITIVES: str[23] = {
    "void", "never", "bool", "type", "str", "cstr", "f16", "f32", "f64", "f128", "error",
    "i8", "i16", "i32", "i64", "i128", "isize", "u8", "u16", "u32", "u64", "u128", "usize",
};

// the path of a namespace, or of an item file may use (not a method; with types, a type), named
// exactly name in a namespace below n: the shallowest (std::io::println for println,
// std::testing::assert for std::assert)
attach fn path_below(this: checker&, n: u32, name: str, file: u32, types: bool) -> std::string? {
    var queue: std::vec<u32> = {};
    put(&queue, n);
    var i: usize = 0;
    while (i < queue.len) {
        val m = *queue.at(i);
        if (i > 0) {
            var here = this.ns(m).children.get(name) != null;
            val l = this.ns(m).names.get(name);
            if (l) {
                for (d) in this.list(*l).items() {
                    var fits = !types;
                    match (this.item_of(d).kind) {
                        .STRUCT(s&) => { fits = true; },
                        .ENUM(e&) => { fits = true; },
                        .TRAIT(a, b) => { fits = true; },
                        .ALIAS(a, t) => { fits = true; },
                        default => {},
                    }
                    match (this.recv_of(d)) {
                        .NONE => {
                            if (fits && this.sees(d, file)) {
                                here = true;
                            }
                        },
                        default => {},
                    }
                }
            }
            if (here) {
                return fmt2("{}::{}", this.ns_path(m, "::"), S(name));
            }
        }
        for (e) in this.ns(m).children.iter() {
            put(&queue, *e.value);
        }
        i += 1;
    }
    return null;
}

// `unknown name 'x'` / `unknown type 'x'`, with a did-you-mean: the path of that exact name in a
// namespace below the one the path names (the root, for a lone name), else a close spelling
attach fn unknown(this: checker&, span: span, what: str, ns: u32, p: path&, locals: bool) -> compile_error {
    val missing = this.missing_part(ns, p);
    var from: u32? = null;
    if (p.segs.len == 1 || this.lookup(ns, p.segs.at(0).name) == null) {
        from = 0;
    } else {
        var prefix: path = { segs: {}, span: p.span };
        for (i) in 0..p.segs.len - 1 {
            put(&prefix.segs, copy *p.segs.at(i));
        }
        val pf = this.lookup_path_ns(ns, &prefix);
        if (pf) {
            match (pf) {
                .NS(n) => { from = n; },
                default => {},
            }
        }
    }
    if (from) {
        val below = this.path_below(from, missing, span.file, what != "name");
        if (below) {
            val e = fail(span, fmt2("unknown {} '{}'", S(what), S(missing)));
            val helped = with_help(move e, fmt("did you mean '{}'?", copy below));
            if (!this.opts.lsp) {
                return helped;
            }
            // (the fix rewrites the path up to the name: std::assert, or println; a name first in
            // the path is its first match, so a type argument after it isn't taken)
            val at = this.lsp_word(span, missing, from != 0) ?? return helped;
            return with_fix(helped, fmt("change to '{}'", copy below), { file: span.file, lo: span.lo, hi: at.hi }, copy below);
        }
    }
    if ((from ?? 0) != 0) {
        val why = this.c_why(from ?? 0, missing) ?? "";
        if (why.len > 0) {
            return with_help(fail(span, fmt2("unknown {} '{}'", S(what), S(missing))), S(why));
        }
    }
    val e = fail(span, fmt2("unknown {} '{}'", S(what), S(missing)));
    if (p.segs.len == 1) {
        // another language's name for it (int, printf)
        if (what == "type") {
            val t = foreign_type(missing);
            if (t) {
                val helped = with_help(move e, fmt("Volt's is {}", S(t)));
                if (!this.opts.lsp) {
                    return helped;
                }
                val at = this.lsp_word(span, missing, true) ?? span;
                return with_fix(helped, fmt("change to '{}'", S(t)), at, S(t));
            }
        } else {
            val how = foreign_name(missing);
            if (how) {
                return with_help(move e, S(how));
            }
        }
    }
    if (p.segs.len == 1 && what != "type") {
        val v = this.variant_named(ns, missing);
        if (v) {
            return with_help(move e, fmt3("{}::{} names the variant; where that enum is wanted, .{} does too", copy v, S(missing), S(missing)));
        }
    }
    var cands = this.path_candidates(ns, p, locals);
    if (what == "type" && p.segs.len == 1) {
        for (k) in PRIMITIVES {
            put(&cands, k);
        }
    }
    val c = closest(missing, &cands);
    if (c) {
        val helped = with_help(move e, fmt("did you mean '{}'?", S(c)));
        if (!this.opts.lsp) {
            return helped;
        }
        val at = this.lsp_word(span, missing, true) ?? span;
        return with_fix(helped, fmt("change to '{}'", S(c)), at, S(c));
    }
    if (what == "type" && p.segs.len == 1 && missing.len == 1 && missing[0] >= 'A' && missing[0] <= 'Z') {
        return with_help(move e, fmt("a type parameter is declared in front of the fn or struct: <{}: type> fn ...", S(missing)));
    }
    return e;
}

// the enum with a variant of this name, declared in namespace ns or in one around it, or none
attach fn variant_named(this: checker&, ns: u32, name: str) -> std::string? {
    var cur: u32? = ns;
    while (cur) {
        val n = cur;
        for (en) in this.ns(n).names.iter() {
            for (d) in this.list(*en.value).items() {
                match (this.item_of(d).kind) {
                    .ENUM(e&) => {
                        for (v&) in e.variants.items() {
                            if (v.name == name) {
                                return S(e.name);
                            }
                        }
                    },
                    default => {},
                }
            }
        }
        cur = this.ns(n).parent;
    }
    return null;
}

// what an error union's value needs before a field or method is used on it
val UNWRAP_HELP: str = "it's an error union: unwrap it with try (or catch) first, then use its value";

// and what an optional's needs
val NULL_HELP: str = "it may be null: if (x) { ... } has its value inside, and x ?? y is y for null";

// a candidate at least 3 letters long whose name begins the wanted one, or that begins with it
// (len for length)
fn prefix_match(want: str, cands: std::vec<str>&) -> str? {
    for (c) in cands.items() {
        val n = if (c.len < want.len) c.len else want.len;
        if (n >= 3 && c[0..n] == want[0..n]) {
            return c;
        }
    }
    return null;
}

// does a value of t have a field len: a str, an array, a slice, or a struct with one (std::vec)?
attach fn has_len(this: checker&, t: u32) -> bool {
    match (*this.t.get(t)) {
        .STR => { return true; },
        .ARRAY(x, n) => { return true; },
        .SLICE(x) => { return true; },
        .STRUCT(s) => {
            for (f&) in this.si(s).fields.items() {
                if (f.name == "len") {
                    return true;
                }
            }
            return false;
        },
        default => { return false; },
    }
}

// the other instance of t's generic type that a method called name is attached to (std::vec<str>, for a
// std::vec<i32>)
attach fn other_instance(this: checker&, t: u32, name: str) -> u32? {
    val fam = this.family_of(t) ?? return null;
    for (d) in this.named(&this.attached, name).items() {
        match (this.recv_of(d)) {
            .VAL(pat) => {
                if (pat != null && this.fn_generics(d).len == 0) {
                    val env = this.new_env({ ns: this.dl(d).ns });
                    val r = this.resolve_type(pat ?? continue, env) catch continue;
                    val rt = this.pointee(r) ?? r;
                    if ((this.family_of(rt) ?? continue) == fam) {
                        return rt;
                    }
                }
            },
            default => {},
        }
    }
    return null;
}

// the decl of the struct t is an instance of
attach fn family_of(this: checker&, t: u32) -> u32? {
    match (*this.t.get(t)) {
        .STRUCT(s) => { return this.si(s).family; },
        default => { return null; },
    }
}

// `T has no method 'x'`: on an error union, that its value needs unwrapping first; else a
// did-you-mean from T's own methods (a close spelling, or one whose name begins the wanted one)
attach fn no_method(this: checker&, span: span, t: u32, name: str) -> compile_error {
    val e = fail(span, fmt2("{} has no method '{}'", this.ty_name(t), S(name)));
    val base = this.t.ref_inner(t) ?? t;
    match (*this.t.get(base)) {
        .ERR_UNION(x, y) => { return with_help(move e, S(UNWRAP_HELP)); },
        .OPT(x) => { return with_help(move e, S(NULL_HELP)); },
        default => {},
    }
    var all: std::vec<str> = {};
    map_keys(&this.attached, &all);
    var names: std::vec<str> = {};
    for (n) in all.items() {
        if (is_operator_fn(n)) {
            continue;
        }
        for (d) in this.named(&this.attached, n).items() {
            if (this.takes_this(d, base)) {
                put(&names, n);
                break;
            }
        }
    }
    if (one_of(name, "len length size count") && this.has_len(base)) {
        return with_help(move e, S("how many it holds is a field: x.len"));
    }
    val of = this.other_instance(base, name);
    if (of) {
        return with_help(move e, fmt("it's a method of {}", this.ty_name(of)));
    }
    if (one_of(name, "append add push_back emplace_back") && has_name(&names, "push")) {
        return with_help(move e, S("did you mean 'push'?"));
    }
    val c = closest(name, &names) ?? prefix_match(name, &names) ?? return e;
    return with_help(move e, fmt("did you mean '{}'?", S(c)));
}

// `T has no field 'x'`, with a did-you-mean from the fields that exist (on an error union: unwrap
// it first)
attach fn no_field(this: checker&, span: span, t: u32, name: str, fields: std::vec<str>&) -> compile_error {
    val e = fail(span, fmt2("{} has no field '{}'", this.ty_name(t), S(name)));
    match (*this.t.get(this.t.ref_inner(t) ?? t)) {
        .ERR_UNION(x, y) => { return with_help(move e, S(UNWRAP_HELP)); },
        .OPT(x) => { return with_help(move e, S(NULL_HELP)); },
        default => {},
    }
    val c: str? = closest(name, fields) ?? (prefix_match(name, fields) ?? return e);
    if (c) {
        val helped = with_help(move e, fmt("did you mean '{}'?", S(c)));
        if (!this.opts.lsp) {
            return helped;
        }
        val at = this.lsp_word(span, name, true) ?? span;
        return with_fix(helped, fmt("change to '{}'", S(c)), at, S(c));
    }
    return e;
}

// the span of name inside an item's span s (all of s when it isn't there): where an error about a
// declaration points
attach fn name_span(this: checker&, s: span, name: str) -> span {
    val text = this.files.at(@cast<usize>(s.file)).text;
    var lo = @cast<usize>(s.lo);
    var hi = @cast<usize>(s.hi);
    if (lo > text.len) {
        lo = text.len;
    }
    if (hi > text.len) {
        hi = text.len;
    }
    if (name.len == 0) {
        return s;
    }
    // like Rust's str::find from the last miss: a match that isn't a whole word skips past itself
    var i = lo;
    while (i + name.len <= hi) {
        if (text[i..i + name.len] == name) {
            val before = i == lo || !is_word_byte(text[i - 1]);
            val after = i + name.len >= hi || !is_word_byte(text[i + name.len]);
            if (before && after) {
                return { file: s.file, lo: @cast<u32>(i), hi: @cast<u32>(i + name.len) };
            }
            i += name.len;
        } else {
            i += 1;
        }
    }
    return s;
}

fn is_word_byte(c: u8) -> bool {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_';
}
