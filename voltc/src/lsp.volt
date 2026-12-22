// voltc lsp: the language server editors talk to (editors/vscode), over stdin and stdout: JSON-RPC
// messages with Content-Length headers, the Language Server Protocol.
//
// Every change re-checks the document's program: std, the document and, in a bolt package, the other
// files of its target and the libraries it can use (one check for all its open documents). While
// checking, the checker records each name it resolves (lsp_refs: where it's
// used, where it's declared, what hover shows) and each local; hover, go to definition and
// references read those. Completion and signature help read the text before the cursor, against
// the last version of the program that parsed.

// ---------- what the checker records (opts.lsp) ----------

// a name used in the program: where it's written, where it's declared, what hover shows
struct lsp_ref {
    at: span;
    def: span;
    label: std::string;
    kind: u8 = 255; // what it is, for semantic tokens (LK_*, lsp_inline.volt); 255: none
    mods: u32 = 0;  // LM_* (readonly for a val)
    decl: u32? = null; // a declared type's decl (hover lists what's attached to it)
    ty: u32? = null;   // a value's type (hover adds its size)
}

// a local variable or parameter: its place, name, type and where it's declared
struct lsp_local {
    c: u32;
    name: str;
    ty: u32;
    def: span;
    mutable: bool = false;
    param: bool = false;
    generic: bool = false; // in an instance of a generic fn: its type is one instance's
}

attach fn lsp_add_local(this: checker&, c: u32, name: str, ty: u32, def: span, mutable: bool, param: bool) -> void {
    // a hidden local (an if binding's or a struct update's) isn't in the source to show
    if (name.len > 0 && name[0] == '@') {
        return;
    }
    this.lsp_local_idx.put(c, this.lsp_locals.len);
    val generic = this.env_at(this.cx.env).generics.len > 0;
    put(&this.lsp_locals, { c: c, name: name, ty: ty, def: def, mutable: mutable, param: param, generic: generic });
}

// parameter `name` of fn decl d, bound to place c
attach fn lsp_param(this: checker&, d: u32, name: str, c: u32, ty: u32) -> void {
    var def = this.item_of(d).span;
    val f = this.fn_decl_of(d) ?? return;
    var mutable = false;
    for (p&) in f.params.items() {
        if (p.name == name) {
            def = p.span;
            mutable = p.mutable;
        }
    }
    this.lsp_add_local(c, name, ty, this.name_span(def, name), mutable, true);
}

// local c used at span
attach fn lsp_local_use(this: checker&, c: u32, name: str, ty: u32, span: span) -> void {
    val i = this.lsp_local_idx.get(c) ?? return;
    val l = this.lsp_locals.at(*i);
    put(&this.lsp_refs, { at: span, def: l.def, label: fmt2("{}: {}", S(name), this.ty_name(ty)), kind: local_kind(l), mods: local_mods(l), ty: ty });
}

// a use of fn decl d (instance inst, when there is one) somewhere in span: a call, or d as a value
attach fn lsp_fn_use(this: checker&, d: u32, inst: u32?, span: span) -> void {
    val f = this.fn_decl_of(d) ?? return;
    this.lsp_fn_use_as(d, inst, span, f.name);
}

// ...written as `written` (a C++ call worked out per use: its instance has a name of its own)
attach fn lsp_fn_use_as(this: checker&, d: u32, inst: u32?, span: span, written: str) -> void {
    val f = this.fn_decl_of(d) ?? return;
    val at = this.lsp_word(span, written, false) ?? return; // not written there: an operator, a hook
    var label = this.lsp_decl_text(d);
    if (written != f.name) {
        label = replace_all(label.as_str(), f.name, written);
    }
    if (label.len() == 0 && inst != null) {
        label = this.lsp_c_signature(inst ?? 0);
    }
    // the name after `fn` (an attribute before it may spell it too)
    var def = this.item_of(d).span;
    val kw = this.lsp_word(def, "fn", false);
    if (kw) {
        def.lo = kw.hi;
    }
    var kind = LK_FUNCTION;
    for (p&) in f.params.items() {
        if (p.name == "this") {
            kind = LK_METHOD;
        }
    }
    put(&this.lsp_refs, { at: at, def: this.name_span(def, f.name), label: move label, kind: kind, decl: d });
}

// field `name` (of type ty) of struct instance sid, used at the end of span (x.name)
attach fn lsp_field_use(this: checker&, sid: u32, name: str, ty: u32, span: span) -> void {
    val at = this.lsp_word(span, name, true) ?? return;
    var def = at;
    match (this.item_of(this.si(sid).decl).kind) {
        .STRUCT(sd&) => {
            for (f&) in sd.fields.items() {
                if (f.name == name) {
                    def = this.name_span(f.span, name);
                }
            }
        },
        default => {},
    }
    put(&this.lsp_refs, { at: at, def: def, kind: LK_PROPERTY, label: fmt2("{}: {}", S(name), this.ty_name(ty)), ty: ty });
}

// decl d (a global), named `name` at the end of span
attach fn lsp_decl_use(this: checker&, d: u32, name: str, span: span, label: std::string) -> void {
    val at = this.lsp_word(span, name, true) ?? return;
    var kind = LK_TYPE;
    var mods: u32 = 0;
    match (this.item_of(d).kind) {
        .STRUCT(s) => { kind = LK_STRUCT; },
        .ENUM(e) => { kind = LK_ENUM; },
        .TRAIT(n, fs) => { kind = LK_INTERFACE; },
        .GLOBAL(l&) => {
            kind = LK_VARIABLE;
            if (!l.mutable) {
                mods = LM_READONLY;
            }
        },
        .FN(f) => { kind = LK_FUNCTION; },
        default => {},
    }
    put(&this.lsp_refs, { at: at, def: this.name_span(this.item_of(d).span, name), label: move label, kind: kind, mods: mods, decl: d });
}

// what hover says about a type: struct point, enum color, error parse_error, trait shape
attach fn lsp_type_label(this: checker&, d: u32, name: str) -> std::string {
    var kw = "type";
    match (this.item_of(d).kind) {
        .STRUCT(s) => { kw = "struct"; },
        .ENUM(e&) => {
            kw = "enum";
            if (e.is_error) {
                kw = "error";
            }
        },
        .TRAIT(n, fs) => { kw = "trait"; },
        .ALIAS(n, t&) => {
            // what it names, as written (a C typedef's type has the `use c` span: no Volt source)
            if (t.span.lo > this.item_of(d).span.lo && @cast<usize>(t.span.file) < this.files.len) {
                return fmt2("type {} = {}", S(name), this.span_text(t.span));
            }
        },
        default => {},
    }
    return fmt2("{} {}", S(kw), S(name));
}

// where name is written in s as a whole word (the first place, or the last); null when it isn't
attach fn lsp_word(this: checker&, s: span, name: str, last: bool) -> span? {
    if (@cast<usize>(s.file) >= this.files.len) {
        return null;
    }
    return find_word(this.files.at(@cast<usize>(s.file)).text, s, name, last);
}

fn find_word(text: str, s: span, name: str, last: bool) -> span? {
    var hi = @cast<usize>(s.hi);
    if (hi > text.len) {
        hi = text.len;
    }
    var found: span? = null;
    var i = @cast<usize>(s.lo);
    while (name.len > 0 && i + name.len <= hi) {
        val before = i == 0 || !is_word_byte(text[i - 1]);
        val after = i + name.len >= text.len || !is_word_byte(text[i + name.len]);
        if (before && after && text[i..i + name.len] == name) {
            found = { file: s.file, lo: @cast<u32>(i), hi: @cast<u32>(i + name.len) };
            if (!last) {
                return found;
            }
            i += name.len;
        } else {
            i += 1;
        }
    }
    return found;
}

// fn instance inst's Volt signature (for a fn read from a C header: it has no declaration to show)
attach fn lsp_c_signature(this: checker&, inst: u32) -> std::string {
    var s = S("fn ");
    val f = this.fi(inst);
    val fd = this.fn_decl_of(f.decl);
    if (fd) {
        s.append(fd.name);
    }
    s.push('(');
    for (i) in 0..f.params.len {
        if (i > 0) {
            s.append(", ");
        }
        s.append(f.params.at(i).name);
        s.append(": ");
        s.append(this.ty_name(f.params.at(i).ty).as_str());
    }
    s.append(") -> ");
    s.append(this.ty_name(f.ret).as_str());
    return s;
}

// fn decl d's declaration as written, without its body, on one line; empty when it isn't written
// in Volt (a fn read from a C header has its `use` as its place)
attach fn lsp_decl_text(this: checker&, d: u32) -> std::string {
    var out: std::string = {};
    val f = this.fn_decl_of(d) ?? return {};
    val sp = this.item_of(d).span;
    // an operator's line starts at `operator`: its name (operator+, or eq for ==) isn't a word there
    var found = this.lsp_word(sp, "fn", false);
    if (found == null || this.lsp_word(sp, f.name, false) == null) {
        found = this.lsp_word(sp, "operator", false);
    }
    val kw = found ?? return {};
    val text = this.files.at(@cast<usize>(sp.file)).text;
    // from the start of the `fn` line (with `attach`, `extern "C"`...), not the attributes before it
    var lo = @cast<usize>(kw.lo);
    while (lo > @cast<usize>(sp.lo) && text[lo - 1] != '\n') {
        lo -= 1;
    }
    var hi = @cast<usize>(sp.hi);
    if (f.body) {
        hi = @cast<usize>(f.body.span.lo);
    }
    if (hi > text.len) {
        hi = text.len;
    }
    var space = false;
    for (i) in lo..hi {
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
    if (out.len() > 0 && out.as_str()[out.len() - 1] == ';') {
        out.bytes.pop();
    }
    return out;
}

// ---------- generic bodies nothing instantiates ----------
// A generic fn's body is checked per instance, so one nothing instantiates records no uses. The
// names in it that resolve without types (fns, types, globals and constants, namespaces, enum
// members by path) are indexed from its syntax: each path whose first name isn't one of the body's
// own (a generic param, a param, a local declared so far in an enclosing block) is looked up in the
// body's namespace. Members (x.name, .NAME, { name: }) need types: their names are only kept, for
// rename to say those uses aren't covered.

// a walked body: its namespace and the body's own names in scope (innermost last), each with whether
// it shadows a type too (a generic param or a comptime local does; a runtime local or param only
// shadows a bare name used as a value, as resolve_type_path and path_expr look them up)
struct lsp_walk {
    ns: u32;
    names: std::vec<str> = {};
    types: std::vec<bool> = {};
    tys: std::vec<ty*> = {}; // each name's type as written (null: none written)
    decl: u32 = 0;           // the fn walked (its generic params' bounds)
    recv: ty* = null;        // its attach block's target: what an untyped `this` is
    scrut: u32? = null;      // the enum the match arm being walked is over (its .VARIANT patterns)
    env: u32? = null;        // the fn's namespace as an env, for resolve_type (made when first needed)
    traits: std::map<u32, std::vec<u32>>* = null; // each trait's fns
}

fn walk_add(w: lsp_walk&, name: str, types: bool) -> void {
    walk_add_ty(w, name, types, null);
}

fn walk_add_ty(w: lsp_walk&, name: str, types: bool, t: ty*) -> void {
    put(&w.names, name);
    put(&w.types, types);
    put(&w.tys, t);
}

// the type written for name, the innermost local or param of that name (null: none written, or
// no such local)
fn walk_ty_of(w: lsp_walk&, name: str) -> ty* {
    var i = w.names.len;
    while (i > 0) {
        i -= 1;
        if (*w.names.at(i) == name) {
            return *w.tys.at(i);
        }
    }
    return null;
}

fn walk_shadows(w: lsp_walk&, name: str, types_only: bool) -> bool {
    for (i) in 0..w.names.len {
        if (*w.names.at(i) == name && (!types_only || *w.types.at(i))) {
            return true;
        }
    }
    return false;
}

// leave a block: the names declared in it go out of scope
fn walk_leave(w: lsp_walk&, mark: usize) -> void {
    while (w.names.len > mark) {
        w.names.pop();
        w.types.pop();
        w.tys.pop();
    }
}

fn ptr_box_ty(o: std::box<ty>?&) -> ty* {
    if ((*o).none) {
        return null;
    }
    return (*o).value.ptr;
}

// index the uses in every generic fn body no checked instance covers (call after checking)
attach fn lsp_generic_bodies(this: checker&) -> void {
    // each trait's fns, for a member on a T its bound names
    var traits: std::map<u32, std::vec<u32>> = {};
    for (di) in 0..this.decls.len {
        val d = @cast<u32>(di);
        val p = this.dl(d).parent ?? continue;
        match (this.item_of(p).kind) {
            .TRAIT(n, fs) => {
                val have = traits.get(p);
                if (have) {
                    put(have, d);
                } else {
                    var v: std::vec<u32> = {};
                    put(&v, d);
                    traits.put(p, move v);
                }
            },
            default => {},
        }
    }
    var checked: std::map<u32, bool> = {};
    for (i) in 0..this.fns.len {
        if (i < this.used.len && *this.used.at(i)) {
            checked.put(this.fi(@cast<u32>(i)).decl, true);
        }
    }
    for (di) in 0..this.decls.len {
        val d = @cast<u32>(di);
        val f = this.fn_decl_of(d) ?? continue;
        if (f.body == null || f.spec != null || f.is_comptime || checked.get(d) != null) {
            continue;
        }
        var in_trait = false;
        val parent = this.dl(d).parent;
        if (parent) {
            match (this.item_of(parent).kind) {
                .TRAIT(n, fs) => { in_trait = true; },
                default => {},
            }
        }
        if (in_trait || this.fn_generics(d).len == 0) {
            continue;
        }
        var w: lsp_walk = { ns: this.dl(d).ns, decl: d, traits: &traits };
        if (parent) {
            match (this.item_of(parent).kind) {
                .ATTACH(tr, tg&, fs) => { w.recv = tg; },
                default => {},
            }
        }
        for (g&) in this.fn_generics(d).items() {
            walk_add(&w, g.name, true);
        }
        for (g&) in this.item_of(d).generics.items() {
            for (b&) in g.bounds.items() {
                this.lsp_walk_ty(&w, b);
            }
        }
        for (p&) in f.params.items() {
            var pt: ty* = null;
            if (p.ty) {
                this.lsp_walk_ty(&w, &p.ty);
                pt = &p.ty;
            }
            walk_add_ty(&w, p.name, p.is_comptime, pt);
        }
        if (f.ret) {
            this.lsp_walk_ty(&w, &f.ret);
        }
        if (f.body) {
            this.lsp_walk_block(&w, &f.body);
        }
    }
}

attach fn lsp_walk_block(this: checker&, w: lsp_walk&, b: block&) -> void {
    val mark = w.names.len;
    for (s&) in b.stmts.items() {
        match (s.kind) {
            .LET(l&) => { this.lsp_walk_let(w, l); },
            .EXPR(e&) => { this.lsp_walk_expr(w, e); },
            .DEFER(e&) => { this.lsp_walk_expr(w, e); },
            .ERR_DEFER(e&) => { this.lsp_walk_expr(w, e); },
            .RESUME(e&) => { this.lsp_walk_expr(w, e); },
            .SUSPEND => {},
            .ITEM(it) => {}, // declared when its comptime fn runs
        }
    }
    walk_leave(w, mark);
}

attach fn lsp_walk_opt(this: checker&, w: lsp_walk&, e: expr*) -> void {
    if (e) {
        val x = e;
        this.lsp_walk_expr(w, x);
    }
}

attach fn lsp_walk_let(this: checker&, w: lsp_walk&, l: let_stmt&) -> void {
    var lt: ty* = null;
    if (l.ty) {
        this.lsp_walk_ty(w, &l.ty);
        lt = &l.ty;
    }
    if (l.init) {
        if (!this.lsp_walk_wanted(w, &l.init, lt)) {
            this.lsp_walk_expr(w, &l.init);
        }
    }
    val mark = w.names.len;
    this.lsp_walk_pat(w, &l.pat); // its names shadow from the next statement on
    if (lt != null && w.names.len == mark + 1) {
        match (l.pat.kind) {
            .BIND(n) => { *w.tys.at(mark) = lt; },
            default => {},
        }
    }
    if (l.is_comptime) {
        for (i) in mark..w.names.len {
            *w.types.at(i) = true; // a comptime local can name a type
        }
    }
}

attach fn lsp_walk_garg(this: checker&, w: lsp_walk&, g: garg&) -> void {
    match (*g) {
        .TYPE(t&) => { this.lsp_walk_ty(w, t); },
        .EXPR(x&) => { this.lsp_walk_expr(w, x); },
    }
}

attach fn lsp_walk_gargs(this: checker&, w: lsp_walk&, gs: std::vec<garg>&) -> void {
    for (g&) in gs.items() {
        this.lsp_walk_garg(w, g);
    }
}

attach fn lsp_walk_expr(this: checker&, w: lsp_walk&, e: expr&) -> void {
    match (e.kind) {
        .PATH(p&) => { this.lsp_walk_path(w, p, false); },
        .DOT_VARIANT(n) => { this.lsp_member_names.put(n, true); },
        .UNARY(op, x) => { this.lsp_walk_expr(w, x); },
        .BINARY(op, a, b) => {
            // s == .LIGHT: a variant of the other side's enum
            if (!this.lsp_walk_wanted(w, a, this.lsp_walk_recv(w, b))) {
                this.lsp_walk_expr(w, a);
            }
            if (!this.lsp_walk_wanted(w, b, this.lsp_walk_recv(w, a))) {
                this.lsp_walk_expr(w, b);
            }
        },
        .ASSIGN(op, a, b) => {
            this.lsp_walk_expr(w, a);
            if (!this.lsp_walk_wanted(w, b, this.lsp_walk_recv(w, a))) {
                this.lsp_walk_expr(w, b);
            }
        },
        .INC_DEC(x, inc) => { this.lsp_walk_expr(w, x); },
        .CAST(x, t&) => {
            this.lsp_walk_expr(w, x);
            this.lsp_walk_ty(w, t);
        },
        .RANGE(a&, b&, incl) => {
            this.lsp_walk_opt(w, ptr_box(a));
            this.lsp_walk_opt(w, ptr_box(b));
        },
        .CALL(f, args&) => {
            var done = false;
            match (f.kind) {
                .FIELD(x, n, g&) => {
                    // x.n(...): a method (or a field holding a fn) of x's type
                    this.lsp_walk_expr(w, x);
                    val gp = ptr_of(g);
                    if (gp) {
                        val ga = gp;
                        this.lsp_walk_gargs(w, ga);
                    }
                    // the name after the receiver (norm.norm()'s second norm)
                    val after: span = { lo: x.span.hi, hi: f.span.hi, file: f.span.file };
                    if (!this.lsp_walk_method(w, x, n, after) && !this.lsp_walk_field(w, x, n, after)) {
                        this.lsp_member_names.put(n, true);
                    }
                    done = true;
                },
                .PATH(p&) => { done = this.lsp_walk_overload(w, p, args); },
                default => {},
            }
            if (!done) {
                this.lsp_walk_expr(w, f);
            }
            for (a&) in args.items() {
                this.lsp_walk_expr(w, a);
            }
        },
        .FIELD(x, n, g&) => {
            this.lsp_walk_expr(w, x);
            val after: span = { lo: x.span.hi, hi: e.span.hi, file: e.span.file };
            if (!this.lsp_walk_field(w, x, n, after)) {
                this.lsp_member_names.put(n, true);
            }
            val gp = ptr_of(g);
            if (gp) {
                val ga = gp;
                this.lsp_walk_gargs(w, ga);
            }
        },
        .INDEX(a, b) => {
            this.lsp_walk_expr(w, a);
            this.lsp_walk_expr(w, b);
        },
        .BUILTIN(n, g&, xs&) => {
            this.lsp_walk_gargs(w, g);
            val ap = ptr_of(xs);
            if (ap) {
                val xa = ap;
                if ((n == "offsetof" || n == "field") && xa.len == 2) {
                    // @offsetof(T, field), @field(x, name): the second is a member's name
                    this.lsp_walk_garg(w, xa.at(0));
                    val fname = garg_name(xa.at(1));
                    if (fname) {
                        this.lsp_member_names.put(fname, true);
                    }
                } else {
                    this.lsp_walk_gargs(w, xa);
                }
            }
        },
        .TUPLE(xs&) => {
            for (x&) in xs.items() {
                this.lsp_walk_expr(w, x);
            }
        },
        .LITERAL(fs&) => {
            for (f&) in fs.items() {
                val fname = f.name;
                if (fname) {
                    this.lsp_member_names.put(fname, true);
                }
                this.lsp_walk_expr(w, &f.value);
            }
        },
        .REPEAT(a, b) => {
            this.lsp_walk_expr(w, a);
            this.lsp_walk_expr(w, b);
        },
        .CLOSURE(cl&) => {
            val mark = w.names.len;
            for (g&) in cl.generics.items() {
                walk_add(w, g.name, true);
            }
            for (p&) in cl.params.items() {
                if (p.ty) {
                    this.lsp_walk_ty(w, &p.ty);
                }
                walk_add(w, p.name, p.is_comptime);
            }
            if (cl.ret) {
                this.lsp_walk_ty(w, &cl.ret);
            }
            this.lsp_walk_block(w, &cl.body);
            walk_leave(w, mark);
        },
        .TRY(x) => { this.lsp_walk_expr(w, x); },
        .AWAIT(x) => { this.lsp_walk_expr(w, x); },
        .ASYNC(x) => { this.lsp_walk_expr(w, x); },
        .MOVE(x) => { this.lsp_walk_expr(w, x); },
        .COPY(x) => { this.lsp_walk_expr(w, x); },
        .CATCH(x, cap&, h) => {
            this.lsp_walk_expr(w, x);
            val mark = w.names.len;
            val cp = ptr_of(cap);
            if (cp) {
                walk_add(w, cp->name, false);
            }
            this.lsp_walk_expr(w, h);
            walk_leave(w, mark);
        },
        .OR_ELSE(a, b) => {
            this.lsp_walk_expr(w, a);
            this.lsp_walk_expr(w, b);
        },
        .RETURN(x&) => { this.lsp_walk_opt(w, ptr_box(x)); },
        .BREAK(l, x&) => { this.lsp_walk_opt(w, ptr_box(x)); },
        .BLOCK(l, b&) => { this.lsp_walk_block(w, b); },
        .LOOP(l, b&) => { this.lsp_walk_block(w, b); },
        .WHILE(l, c, b&) => {
            this.lsp_walk_expr(w, c);
            this.lsp_walk_block(w, b);
        },
        .FOR(fl) => {
            this.lsp_walk_expr(w, &fl.iter);
            val mark = w.names.len;
            if (fl.acc) {
                val acc = &fl.acc;
                this.lsp_walk_let(w, acc);
            }
            for (b&) in fl.bindings.items() {
                walk_add(w, b.name, false);
            }
            if (fl.map) {
                this.lsp_walk_expr(w, &fl.map);
            }
            this.lsp_walk_block(w, &fl.body);
            walk_leave(w, mark);
        },
        .IF(n&) => {
            this.lsp_walk_expr(w, n.cond);
            this.lsp_walk_block(w, &n.then);
            this.lsp_walk_opt(w, ptr_box(&n.els));
        },
        .MATCH(m&) => {
            this.lsp_walk_expr(w, m.scrut);
            // .VARIANT patterns: the scrutinee's enum, when its type is written
            var over: u32? = null;
            val st = this.lsp_walk_recv(w, m.scrut);
            if (st) {
                over = this.lsp_walk_named(w, st);
            }
            for (a&) in m.arms.items() {
                val mark = w.names.len;
                val outer = w.scrut;
                w.scrut = over;
                this.lsp_walk_pat(w, &a.pat);
                w.scrut = outer;
                if (a.guard) {
                    this.lsp_walk_expr(w, &a.guard);
                }
                this.lsp_walk_expr(w, &a.body);
                walk_leave(w, mark);
            }
        },
        // no names in these (a new kind that binds or names one is a compile error here)
        .INT(x) => {},
        .FLOAT(x, q) => {},
        .CHAR(x) => {},
        .STR(x&) => {},
        .BOOL(x) => {},
        .NULL => {},
        .THIS => {},
        .ERROR_ANY => {},
        .CONTINUE(l) => {},
        .TYPE_BODY(b) => {}, // a type built at compile time: its members are its own
    }
}

// a pattern: the enum members it names by path, its literals; the names it binds come into scope
attach fn lsp_walk_pat(this: checker&, w: lsp_walk&, p: pat&) -> void {
    match (p.kind) {
        .WILD => {},
        .BIND(n) => { walk_add(w, n, false); },
        .BIND_REF(n) => { walk_add(w, n, false); },
        .LIT(x&) => { this.lsp_walk_expr(w, x); },
        .RANGE(a&, b&, incl) => {
            this.lsp_walk_expr(w, a);
            this.lsp_walk_expr(w, b);
        },
        .CTOR(c&, subs&) => {
            match (*c) {
                .PATH(cp&) => {
                    if (cp.segs.len == 1) {
                        // circle(c): a variant of the scrutinee's enum (ctor_pat), whatever else is named so
                        val n = cp.segs.at(0).name;
                        if (w.scrut == null || !this.lsp_walk_variant(w.scrut ?? 0, n, cp.span)) {
                            this.lsp_member_names.put(n, true);
                        }
                    } else {
                        this.lsp_walk_path(w, cp, false);
                    }
                },
                .DOT(n) => {
                    // the name right after the dot, not a payload binding of that name
                    val at: span = { lo: p.span.lo, hi: p.span.lo + 1 + @cast<u32>(n.len), file: p.span.file };
                    if (w.scrut == null || !this.lsp_walk_variant(w.scrut ?? 0, n, at)) {
                        this.lsp_member_names.put(n, true);
                    }
                },
            }
            // a payload's patterns aren't over the scrutinee's enum
            val outer = w.scrut;
            w.scrut = null;
            val sp = ptr_of(subs);
            if (sp) {
                for (s&) in sp->items() {
                    this.lsp_walk_pat(w, s);
                }
            }
            w.scrut = outer;
        },
        .TUPLE(subs&) => {
            for (s&) in subs.items() {
                this.lsp_walk_pat(w, s);
            }
        },
        .SLICE(subs&, rest&) => {
            for (s&) in subs.items() {
                this.lsp_walk_pat(w, s);
            }
            val rp = ptr_of(rest);
            if (rp) {
                val rn = rp->name;
                if (rn) {
                    walk_add(w, rn, false);
                }
            }
        },
    }
}

attach fn lsp_walk_ty(this: checker&, w: lsp_walk&, t: ty&) -> void {
    match (t.kind) {
        .PATH(p&) => { this.lsp_walk_path(w, p, true); },
        .REF(x) => { this.lsp_walk_ty(w, x); },
        .PTR(x) => { this.lsp_walk_ty(w, x); },
        .OPTIONAL(x) => { this.lsp_walk_ty(w, x); },
        .SLICE(x) => { this.lsp_walk_ty(w, x); },
        .PACK(x) => { this.lsp_walk_ty(w, x); },
        .ARRAY(x, n&) => {
            this.lsp_walk_ty(w, x);
            this.lsp_walk_opt(w, ptr_box(n));
        },
        .TUPLE(es&) => {
            for (el&) in es.items() {
                this.lsp_walk_ty(w, &el.ty);
            }
        },
        .ERROR_UNION(a&, b) => {
            val ap = ptr_box_ty(a);
            if (ap) {
                val at = ap;
                this.lsp_walk_ty(w, at);
            }
            this.lsp_walk_ty(w, b);
        },
        .FN(ft&) => {
            for (x&) in ft.params.items() {
                this.lsp_walk_ty(w, x);
            }
            this.lsp_walk_ty(w, ft.ret);
        },
        .EXPR(x) => { this.lsp_walk_expr(w, x); },
        .RESOLVED(id) => {},
    }
}

// a path in a walked body: recorded as a checked use of what it names would be
attach fn lsp_walk_path(this: checker&, w: lsp_walk&, p: path&, is_type: bool) -> void {
    for (s&) in p.segs.items() {
        if (s.args) {
            this.lsp_walk_gargs(w, &s.args);
        }
    }
    val head = p.segs.at(0).name;
    // the body's own name: a local or param only as a bare value (path_expr), a generic param or
    // comptime local anywhere (resolve_type_path; T::member needs a type)
    if (walk_shadows(w, head, is_type || !p.is_single())) {
        return;
    }
    var f: found? = null;
    val refs = this.lsp_refs.len;
    if (p.segs.len == 1) {
        f = this.lookup(w.ns, head);
    } else {
        f = this.lookup_path_ns(w.ns, p);
    }
    if (f == null) {
        if (p.segs.len > 1) {
            // the prefix's lookup records its namespaces again
            while (this.lsp_refs.len > refs) {
                this.lsp_refs.pop();
            }
            this.lsp_walk_member_path(w, p);
        }
        return;
    }
    val last = p.last();
    match (f ?? found::NS(0)) {
        .DECLS(l) => {
            // a call by name reaches a fn without a receiver: one is recorded, overloads need types
            var only: u32? = null;
            var fns = 0;
            for (d&) in this.list(l).items() {
                val fd = this.fn_decl_of(*d);
                if (fd) {
                    if (fd.params.len == 0 || fd.params.at(0).name != "this") {
                        only = *d;
                        fns += 1;
                    }
                }
            }
            val d0 = *this.list(l).at(0);
            match (this.item_of(d0).kind) {
                .GLOBAL(x) => {
                    if (!is_type) {
                        this.lsp_decl_use(d0, last, p.span, this.lsp_global_label(d0, last));
                    }
                    return;
                },
                default => {},
            }
            if (!is_type && fns == 1 && only != null) {
                this.lsp_fn_use(only ?? 0, null, p.span);
                return;
            }
            this.lsp_walk_type_decl(l, last, p.span);
        },
        .NS(n) => { this.lsp_ns_use(last, p.span); },
    }
}

// the type among decls l, recorded as named at the end of span; the type's decl when there is one
attach fn lsp_walk_type_decl(this: checker&, l: u32, name: str, span: span) -> u32? {
    for (d&) in this.list(l).items() {
        var is_type = false;
        match (this.item_of(*d).kind) {
            .STRUCT(s) => { is_type = s.spec == null; },
            .ENUM(x) => { is_type = true; },
            .TRAIT(n, fs) => { is_type = true; },
            .ALIAS(n, t) => { is_type = true; },
            default => {},
        }
        if (is_type) {
            this.lsp_decl_use(*d, name, span, this.lsp_type_label(*d, name));
            return *d;
        }
    }
    return null;
}

// Type::member: the type, and the member when it's an enum's variant (others need the type's
// members worked out)
attach fn lsp_walk_member_path(this: checker&, w: lsp_walk&, p: path&) -> void {
    var segs: std::vec<path_seg> = {};
    for (i) in 0..(p.segs.len - 1) {
        put(&segs, copy *p.segs.at(i));
    }
    val prefix: path = { segs: move segs, span: p.span };
    var f: found? = null;
    if (prefix.segs.len == 1) {
        f = this.lookup_in(w.ns, prefix.segs.at(0).name, true);
    } else {
        f = this.lookup_path_ns(w.ns, &prefix);
    }
    match (f ?? return) {
        .DECLS(l) => {
            val d = this.lsp_walk_type_decl(l, prefix.last(), p.span) ?? return;
            val name = p.last();
            match (this.item_of(d).kind) {
                .ENUM(e&) => {
                    for (v&) in e.variants.items() {
                        if (v.name == name) {
                            val at = this.lsp_word(p.span, name, true) ?? return;
                            put(&this.lsp_refs, { at: at, def: this.name_span(v.span, name), label: fmt2("{}::{}", S(e.name), S(name)), kind: LK_ENUM_MEMBER });
                        }
                    }
                },
                .STRUCT(s) => {
                    // a static fn attached to a struct that isn't generic: the one of that name
                    if (this.item_of(d).generics.len > 0) {
                        return;
                    }
                    val pt: ty = { kind: type_kind::PATH(copy prefix), span: prefix.span };
                    val t = this.lsp_walk_type_id(w, &pt) ?? return;
                    var only: u32? = null;
                    var count = 0;
                    for (m) in this.named(&this.attached, name).items() {
                        if (static_fits_lsp(this, m, t)) {
                            only = m;
                            count += 1;
                        }
                    }
                    // the last segment's name (a type and its fn may share it)
                    if (count == 1 && p.segs.at(p.segs.len - 1).args == null) {
                        val at: span = { lo: p.span.hi - @cast<u32>(name.len), hi: p.span.hi, file: p.span.file };
                        this.lsp_fn_use(only ?? 0, null, at);
                    }
                },
                default => {},
            }
        },
        default => {},
    }
}

fn static_fits_lsp(c: checker&, d: u32, t: u32) -> bool {
    return !c.catch_all(d) && c.static_fits(d, t);
}

// the struct or enum a written type names (through & and *), when the walk can tell: not one of
// the body's generic params or comptime locals
attach fn lsp_walk_named(this: checker&, w: lsp_walk&, t: ty*) -> u32? {
    match (t->kind) {
        .REF(x) => { return this.lsp_walk_named(w, x.ptr); },
        .PTR(x) => { return this.lsp_walk_named(w, x.ptr); },
        .PATH(p&) => {
            if (walk_shadows(w, p.segs.at(0).name, true)) {
                return null;
            }
            val refs = this.lsp_refs.len;
            var f: found? = null;
            if (p.segs.len == 1) {
                f = this.lookup(w.ns, p.segs.at(0).name);
            } else {
                f = this.lookup_path_ns(w.ns, p);
            }
            while (this.lsp_refs.len > refs) {
                this.lsp_refs.pop(); // the type's own uses are recorded where it's written
            }
            match (f ?? return null) {
                .DECLS(l) => {
                    for (d&) in this.list(l).items() {
                        match (this.item_of(*d).kind) {
                            .STRUCT(s) => {
                                if (s.spec == null) {
                                    return *d;
                                }
                            },
                            .ENUM(e) => { return *d; },
                            default => {},
                        }
                    }
                },
                default => {},
            }
            return null;
        },
        default => { return null; },
    }
}

// a written type without its & and *, resolved (null: it doesn't resolve on its own, a generic
// param's say)
attach fn lsp_walk_type_id(this: checker&, w: lsp_walk&, t: ty*) -> u32? {
    if (t == null) {
        return null;
    }
    match (t->kind) {
        .REF(x) => { return this.lsp_walk_type_id(w, x.ptr); },
        .PTR(x) => { return this.lsp_walk_type_id(w, x.ptr); },
        default => {},
    }
    val tr = t;
    val refs = this.lsp_refs.len;
    if (w.env == null) {
        w.env = this.new_env({ ns: w.ns });
    }
    val genv = w.env ?? 0;
    val r = this.resolve_type(&*tr, genv) catch |e| {
        while (this.lsp_refs.len > refs) {
            this.lsp_refs.pop();
        }
        return null;
    };
    while (this.lsp_refs.len > refs) {
        this.lsp_refs.pop();
    }
    return r;
}

// the type written for receiver x: a local's or param's, or an untyped `this`'s (its attach
// block's target); null when the walk can't tell
attach fn lsp_walk_recv(this: checker&, w: lsp_walk&, x: expr&) -> ty* {
    match (x.kind) {
        .PATH(p&) => {
            if (!p.is_single()) {
                return null;
            }
            return walk_ty_of(w, p.segs.at(0).name);
        },
        .THIS => {
            val t = walk_ty_of(w, "this");
            if (t == null && walk_shadows(w, "this", false)) {
                return w.recv;
            }
            return t;
        },
        default => { return null; },
    }
}

// x.n where x's type is written and names a struct with a field n: recorded
attach fn lsp_walk_field(this: checker&, w: lsp_walk&, x: expr&, n: str, span: span) -> bool {
    val t = this.lsp_walk_recv(w, x);
    if (t == null) {
        return false;
    }
    val d = this.lsp_walk_named(w, t) ?? return false;
    val at = this.lsp_word(span, n, true) ?? return false;
    return this.lsp_struct_field(d, n, at);
}

// field n of struct decl d, used at `at`: recorded when d has it
attach fn lsp_struct_field(this: checker&, d: u32, n: str, at: span) -> bool {
    match (this.item_of(d).kind) {
        .STRUCT(sd&) => {
            for (f&) in sd.fields.items() {
                if (f.name == n) {
                    put(&this.lsp_refs, { at: at, def: this.name_span(f.span, n), kind: LK_PROPERTY, label: fmt2("{}: {}", S(n), this.span_text(f.ty.span)) });
                    return true;
                }
            }
        },
        default => {},
    }
    return false;
}

// .n as a variant of enum decl d, at the end of span: recorded when d has it
attach fn lsp_walk_variant(this: checker&, d: u32, n: str, span: span) -> bool {
    match (this.item_of(d).kind) {
        .ENUM(e&) => {
            for (v&) in e.variants.items() {
                if (v.name == n) {
                    val at = this.lsp_word(span, n, true) ?? return false;
                    put(&this.lsp_refs, { at: at, def: this.name_span(v.span, n), label: fmt2("{}::{}", S(e.name), S(n)), kind: LK_ENUM_MEMBER });
                    return true;
                }
            }
        },
        default => {},
    }
    return false;
}

// e where a value of the written type t is wanted: a .VARIANT of t's enum, or a literal of t's
// struct (its field names). True when e was walked here
attach fn lsp_walk_wanted(this: checker&, w: lsp_walk&, e: expr&, t: ty*) -> bool {
    if (t == null) {
        return false;
    }
    match (e.kind) {
        .DOT_VARIANT(n) => {
            val d = this.lsp_walk_named(w, t) ?? return false;
            return this.lsp_walk_variant(d, n, e.span);
        },
        .LITERAL(fs&) => {
            val d = this.lsp_walk_named(w, t) ?? return false;
            var lo = e.span.lo;
            for (f&) in fs.items() {
                val fname = f.name;
                if (fname) {
                    // the name is the last of it before its value
                    val before: span = { lo: lo, hi: f.value.span.lo, file: e.span.file };
                    val at = this.lsp_word(before, fname, true);
                    if (at == null || !this.lsp_struct_field(d, fname, at ?? before)) {
                        this.lsp_member_names.put(fname, true);
                    }
                }
                this.lsp_walk_expr(w, &f.value);
                lo = f.value.span.hi;
            }
            return true;
        },
        default => { return false; },
    }
}

// x.n(...) where x's type is written: the one method n of a struct or enum the program names (not
// a generic one: its methods depend on its args), or of a generic param through its bounds (one
// bound trait has an n). True when recorded
attach fn lsp_walk_method(this: checker&, w: lsp_walk&, x: expr&, n: str, span: span) -> bool {
    val t = this.lsp_walk_recv(w, x);
    if (t == null) {
        return false;
    }
    var only: u32? = null;
    var count = 0;
    val bounds = this.lsp_walk_bounds(w, t);
    if (bounds) {
        for (tr) in bounds.items() {
            val fs = w.traits->get(tr) ?? continue;
            for (m) in fs.items() {
                val fd = this.fn_decl_of(m) ?? continue;
                if (fd.name == n) {
                    only = m;
                    count += 1;
                }
            }
        }
    } else {
        val d = this.lsp_walk_named(w, t) ?? return false;
        if (this.item_of(d).generics.len > 0) {
            return false;
        }
        val tid = this.lsp_walk_type_id(w, t) ?? return false;
        for (m) in this.named(&this.attached, n).items() {
            if (!this.catch_all(m) && this.takes_this(m, tid)) {
                only = m;
                count += 1;
            }
        }
    }
    if (count != 1) {
        return false;
    }
    this.lsp_fn_use(only ?? 0, null, span);
    return true;
}

// the traits a generic param's bounds name, when written type t is one of the walked fn's
// generic params (through & and *); null when it isn't
attach fn lsp_walk_bounds(this: checker&, w: lsp_walk&, t: ty*) -> std::vec<u32>? {
    match (t->kind) {
        .REF(x) => { return this.lsp_walk_bounds(w, x.ptr); },
        .PTR(x) => { return this.lsp_walk_bounds(w, x.ptr); },
        .PATH(p&) => {
            if (!p.is_single() || p.segs.at(0).args != null) {
                return null;
            }
            val n = p.segs.at(0).name;
            for (g&) in this.fn_generics(w.decl).items() {
                if (g.name != n) {
                    continue;
                }
                var out: std::vec<u32> = {};
                for (b) in g.bounds.items() {
                    val bt = b ?? continue;
                    val tr = this.lsp_walk_trait(w, bt) ?? continue;
                    put(&out, tr);
                }
                return out;
            }
            return null;
        },
        default => { return null; },
    }
}

// the trait a bound names
attach fn lsp_walk_trait(this: checker&, w: lsp_walk&, t: ty*) -> u32? {
    match (t->kind) {
        .PATH(p&) => {
            val refs = this.lsp_refs.len;
            var f: found? = null;
            if (p.segs.len == 1) {
                f = this.lookup(w.ns, p.segs.at(0).name);
            } else {
                f = this.lookup_path_ns(w.ns, p);
            }
            while (this.lsp_refs.len > refs) {
                this.lsp_refs.pop();
            }
            match (f ?? return null) {
                .DECLS(l) => {
                    for (d&) in this.list(l).items() {
                        match (this.item_of(*d).kind) {
                            .TRAIT(tn, fs) => { return *d; },
                            default => {},
                        }
                    }
                },
                default => {},
            }
            return null;
        },
        default => { return null; },
    }
}

// a call to an overloaded fn by name (pick(3)): the one overload whose params take the args as
// written (a number literal any number type of that kind, a string literal str, a bool literal
// bool, a local whose type is written that type, as written). True when recorded
attach fn lsp_walk_overload(this: checker&, w: lsp_walk&, p: path&, args: std::vec<expr>&) -> bool {
    if (!p.is_single() || p.segs.at(0).args != null || walk_shadows(w, p.segs.at(0).name, false)) {
        return false;
    }
    val refs = this.lsp_refs.len;
    val f = this.lookup(w.ns, p.segs.at(0).name);
    while (this.lsp_refs.len > refs) {
        this.lsp_refs.pop();
    }
    var cands: std::vec<u32> = {};
    match (f ?? return false) {
        .DECLS(l) => {
            for (d&) in this.list(l).items() {
                val fd = this.fn_decl_of(*d) ?? continue;
                if (fd.params.len == args.len && (fd.params.len == 0 || fd.params.at(0).name != "this") && this.fn_generics(*d).len == 0) {
                    put(&cands, *d);
                }
            }
        },
        default => { return false; },
    }
    if (cands.len < 2) {
        return false; // one: lsp_walk_path records it
    }
    for (c) in cands.items() {
        val fd = this.fn_decl_of(c) ?? return false;
        for (pp&) in fd.params.items() {
            if (pp.ty == null || !is_prim_name(this.span_text(pp.ty.value.span).as_str())) {
                return false;
            }
        }
    }
    var only: u32? = null;
    var count = 0;
    for (c) in cands.items() {
        if (this.lsp_walk_args_fit(w, c, args)) {
            only = c;
            count += 1;
        }
    }
    if (count != 1) {
        return false;
    }
    this.lsp_fn_use(only ?? 0, null, p.span);
    // the args are walked by the caller; the path's own segments have no generic args
    return true;
}

// do fn d's params take args, as written
attach fn lsp_walk_args_fit(this: checker&, w: lsp_walk&, d: u32, args: std::vec<expr>&) -> bool {
    val fd = this.fn_decl_of(d) ?? return false;
    for (i) in 0..args.len {
        val pp = fd.params.at(i);
        if (pp.ty == null) {
            return false;
        }
        val want = this.span_text(pp.ty.value.span);
        val w2 = want.as_str();
        var fits = false;
        match (args.at(i).kind) {
            .INT(x) => { fits = is_int_name(w2); },
            .FLOAT(x, q) => { fits = w2 == "f16" || w2 == "f32" || w2 == "f64" || w2 == "f128"; },
            .STR(x&) => { fits = w2 == "str"; },
            .BOOL(x) => { fits = w2 == "bool"; },
            .PATH(ap&) => {
                if (ap.is_single()) {
                    val lt = walk_ty_of(w, ap.segs.at(0).name);
                    if (lt) {
                        fits = this.span_text(lt->span).as_str() == w2;
                    }
                }
            },
            default => {},
        }
        if (!fits) {
            return false;
        }
    }
    return true;
}

fn is_prim_name(n: str) -> bool {
    return is_int_name(n) || n == "f16" || n == "f32" || n == "f64" || n == "f128" || n == "str" || n == "bool" || n == "char";
}

fn is_int_name(n: str) -> bool {
    val names: str[] = { "i8", "i16", "i32", "i64", "i128", "u8", "u16", "u32", "u64", "u128", "isize", "usize" };
    for (x) in names {
        if (x == n) {
            return true;
        }
    }
    return false;
}

// what hover says about global d, named `name`, without checking it: its type once checked, else
// as declared
attach fn lsp_global_label(this: checker&, d: u32, name: str) -> std::string {
    val g = this.global_c.get(d);
    if (g) {
        return fmt2("{}: {}", S(name), this.ty_name(g.ty));
    }
    match (this.item_of(d).kind) {
        .GLOBAL(l&) => {
            if (l.ty) {
                return fmt2("{}: {}", S(name), this.span_text(l.ty.span));
            }
        },
        default => {},
    }
    return S(name);
}

// ---------- JSON pieces ----------

// the builtin or attribute named name
fn find_builtin(name: str) -> attr_def? {
    for (d&) in builtin_defs().items() {
        if (d.name == name) {
            return *d;
        }
    }
    for (d&) in attr_defs().items() {
        if (d.name == name) {
            return *d;
        }
    }
    return null;
}

// a text and where each of its lines starts, for LSP's positions (a line, and a column in UTF-16
// code units)
struct lsp_text {
    text: str;
    starts: std::vec<usize>;
}

fn lines_of(text: str) -> lsp_text {
    var starts: std::vec<usize> = {};
    put(&starts, 0);
    for (i) in 0..text.len {
        // a line ends with \n, \r\n or a \r of its own
        if (text[i] == '\n' || (text[i] == '\r' && (i + 1 >= text.len || text[i + 1] != '\n'))) {
            put(&starts, i + 1);
        }
    }
    return { text: text, starts: move starts };
}

// the line offset at is on
attach fn line_at(this: lsp_text&, at: usize) -> usize {
    var lo: usize = 0;
    var hi = this.starts.len;
    while (hi - lo > 1) {
        val mid = (lo + hi) / 2;
        if (*this.starts.at(mid) <= at) {
            lo = mid;
        } else {
            hi = mid;
        }
    }
    return lo;
}

// the LSP position of byte offset at0
attach fn position(this: lsp_text&, at0: usize) -> std::json::value {
    var at = at0;
    if (at > this.text.len) {
        at = this.text.len;
    }
    val line = this.line_at(at);
    var units: usize = 0;
    for (i) in *this.starts.at(line)..at {
        units += utf16_units(this.text[i]);
    }
    var p = std::json::object();
    p.set("line", std::json::number(@cast<f64>(line)));
    p.set("character", std::json::number(@cast<f64>(units)));
    return p;
}

attach fn range(this: lsp_text&, s: span) -> std::json::value {
    var r = std::json::object();
    r.set("start", this.position(@cast<usize>(s.lo)));
    r.set("end", this.position(@cast<usize>(s.hi)));
    return r;
}

// the byte offset of LSP position pos (past a line's end: its end; past the last line: the text's)
attach fn offset(this: lsp_text&, pos: std::json::value&) -> usize {
    val line = @cast<usize>(pos.get("line").as_num() ?? 0.0);
    val col = @cast<usize>(pos.get("character").as_num() ?? 0.0);
    if (line >= this.starts.len) {
        return this.text.len;
    }
    var i = *this.starts.at(line);
    var units: usize = 0;
    while (i < this.text.len && this.text[i] != '\n' && this.text[i] != '\r' && units < col) {
        units += utf16_units(this.text[i]);
        i += 1;
        while (i < this.text.len && this.text[i] >= 128 && this.text[i] < 192) {
            i += 1;
        }
    }
    return i;
}

// UTF-16 code units for the character a UTF-8 byte starts (0 for a continuation byte)
fn utf16_units(b: u8) -> usize {
    if (b >= 240) {
        return 2;
    }
    if (b >= 128 && b < 192) {
        return 0;
    }
    return 1;
}

// one text against another that differs from it by an edit: what they share at the start and the
// end only moved (the lengths of both, and of the texts)
struct lsp_shift {
    head: usize;
    tail: usize;
    from: usize;
    to: usize;
}

fn shift_of(from: str, to: str) -> lsp_shift {
    var n = from.len;
    if (to.len < n) {
        n = to.len;
    }
    var head: usize = 0;
    while (head < n && from[head] == to[head]) {
        head += 1;
    }
    var tail: usize = 0;
    while (tail < n - head && from[from.len - 1 - tail] == to[to.len - 1 - tail]) {
        tail += 1;
    }
    return { head: head, tail: tail, from: from.len, to: to.len };
}

// where offset at of the first text is in the second; null inside the edit
attach fn moved(this: lsp_shift&, at: usize) -> usize? {
    if (at <= this.head) {
        return at;
    }
    if (at <= this.from && this.from - at <= this.tail) {
        return this.to - (this.from - at);
    }
    return null;
}

// where span s of the first text is in the second; null when the edit touched it
attach fn moved_span(this: lsp_shift&, s: span) -> span? {
    if (@cast<usize>(s.hi) <= this.head) {
        return s;
    }
    // (one that starts where the edit is was after it, whole)
    if (@cast<usize>(s.lo) + this.tail < this.from) {
        return null;
    }
    val by = @cast<i64>(this.to) - @cast<i64>(this.from);
    return { file: s.file, lo: @cast<u32>(@cast<i64>(s.lo) + by), hi: @cast<u32>(@cast<i64>(s.hi) + by) };
}

fn contains(s: span, file: u32, at: usize) -> bool {
    return s.file == file && @cast<usize>(s.lo) <= at && at <= @cast<usize>(s.hi);
}

// a file:// URI's path, %XX escapes decoded
fn uri_path(uri: str) -> std::string {
    var s = uri;
    if (starts_with(s, "file://")) {
        s = s[7..s.len];
    }
    var out: std::string = {};
    var i: usize = 0;
    // file://host/dir: on Windows the share //host/dir, elsewhere /dir
    if (s.len < uri.len && s.len > 0 && s[0] != '/') {
        while (i < s.len && s[i] != '/') {
            i += 1;
        }
        comptime if (@cfg("os", "windows")) {
            if (s[0..i] != "localhost") {
                out.append("//");
                i = 0;
            }
        }
    }
    while (i < s.len) {
        if (s[i] == '%' && i + 2 < s.len) {
            val hi = digit_value(s[i + 1]);
            val lo = digit_value(s[i + 2]);
            if (hi < 16 && lo < 16) {
                out.push(@cast<u8>(hi * 16 + lo));
                i += 3;
                continue;
            }
        }
        out.push(s[i]);
        i += 1;
    }
    // Windows: file:///C:/dir (VS Code's file:///c%3A/dir) is the path C:/dir
    val o = out.as_str();
    if (o.len >= 3 && o[0] == '/' && o[2] == ':' && ((o[1] >= 'a' && o[1] <= 'z') || (o[1] >= 'A' && o[1] <= 'Z'))) {
        return one_path(o[1..o.len]);
    }
    return one_path(o);
}

// the file:// URI of a path (Windows' C:\dir is file:///C:/dir)
fn path_uri(path: str) -> std::string {
    var out = S("file://");
    if (path.len >= 2 && path[1] == ':') {
        out.push('/');
    }
    var p = path;
    comptime if (@cfg("os", "windows")) {
        if (starts_with(p, "//")) {
            p = p[2..p.len]; // a share: //host/dir is file://host/dir
        }
    }
    val hex = "0123456789ABCDEF";
    for (b) in p {
        if (b == '\\') {
            out.push('/');
        } else if (is_alnum(b) || b == '/' || b == '-' || b == '.' || b == '_' || b == '~' || b == ':') {
            out.push(b);
        } else {
            out.push('%');
            out.push(hex[@cast<usize>(b >> 4)]);
            out.push(hex[@cast<usize>(b & 15)]);
        }
    }
    return out;
}

// ---------- the server ----------

// one check of a program: std, the libraries it can use and its files. Every open document of the
// program shares it
struct lsp_check {
    key: std::string;        // which program (lsp_program's key)
    chk: std::box<checker>;  // with the index; it points into src
    src: std::box<sources>;
    partial: bool = false;   // of the items that parsed (no check of all of them has parsed yet)
}

// an open document, and its program's last check that parsed (before any did, of the items that
// parsed)
struct lsp_doc {
    uri: std::string;
    path: std::string;
    key: std::string;            // its program's
    text: std::string = {};
    chk: checker* = null;        // its program's lsp_check: the checker, the sources...
    src: sources* = null;
    file: u32 = 0;               // ...and which of them it is
    dirty: bool = false;         // changed since the last check
    stale: bool = false;         // another file of its program changed since
    published: std::string = {}; // the diagnostics the client has
}

struct lsp_server {
    std_dir: std::string? = null;
    hint_types: bool = true;  // inlay hints the client asked for (initializationOptions)
    hint_params: bool = true;
    hint_braces: bool = true;
    docs: std::vec<lsp_doc> = {};
    checks: std::vec<lsp_check> = {}; // one per program with an open document
    begun: bool = false; // initialize was answered
    watch: bool = false; // the client can watch files for the server
    down: bool = false;  // shutdown was asked for: exit is expected
    took: i64 = 0;       // how long the last check did (nanoseconds)
    bolt: std::vec<bolt_libs> = {}; // per bolt package root
}

// what `bolt metadata` says about the package at root: the libraries its code can use (its own and
// every dependency's) and the sources of its other targets; with the files that answer depends on
// (its bolt.toml, bolt.lock and the dependencies' bolt.toml) as they were
struct bolt_libs {
    root: std::string;
    answered: bool = false; // bolt ran and knew every dependency
    names: std::vec<std::string> = {};
    dirs: std::vec<std::string> = {};
    targets: std::vec<std::string> = {};
    from: std::vec<std::string> = {};
    texts: std::vec<std::string> = {};
    asked: i64 = 0;           // when bolt was asked last (unix nanoseconds)
    failed: std::string = {}; // why it didn't answer, as the client was told
}

// how long a bolt that failed isn't asked again (nanoseconds): it's asked at a check, and typing
// makes many
val BOLT_RETRY: i64 = 5000000000;

// the libraries for the package at root, asked for again when a file they came from changed (and
// now and then while bolt has no answer: `bolt fetch` changes none of them)
attach fn libs_for(this: lsp_server&, root: str) -> bolt_libs& {
    var at: usize? = null;
    for (i) in 0..this.bolt.len {
        if (this.bolt.at(i).root.as_str() == root) {
            at = i;
        }
    }
    if (at == null) {
        put(&this.bolt, { root: S(root) });
        at = this.bolt.len - 1;
    }
    val b = this.bolt.at(at ?? 0);
    var same = b.answered || std::time::unix_nanos() - b.asked < BOLT_RETRY;
    for (i) in 0..b.from.len {
        val now = std::fs::read_file(b.from.at(i).as_str()) catch S("");
        same = same && now.as_str() == b.texts.at(i).as_str();
    }
    if (!same) {
        read_bolt(b);
    }
    return b;
}

// b depends on the file at path
fn bolt_from(b: bolt_libs&, path: std::string) -> void {
    put(&b.texts, std::fs::read_file(path.as_str()) catch S(""));
    put(&b.from, move path);
}

// `bolt metadata` for the package at out.root. No libraries when bolt can't be run or fails (a git
// dependency not fetched yet: the server stays offline); the client's log says why
fn read_bolt(out: bolt_libs&) -> void {
    out.answered = false;
    out.names = {};
    out.dirs = {};
    out.targets = {};
    out.from = {};
    out.texts = {};
    val toml = fmt("{}/bolt.toml", copy out.root);
    bolt_from(out, copy toml);
    val r = ask_bolt(toml.as_str());
    out.asked = std::time::unix_nanos();
    if (r.code != 0) {
        bolt_failed(out, S(r.err.as_str().trim()));
        return;
    }
    val meta = std::json::parse(r.out.as_str()) catch |e| {
        bolt_failed(out, S("bolt metadata wrote no JSON"));
        return;
    };
    out.answered = true;
    out.failed = {};
    // bolt names real paths, an editor can have the package open through a link
    val real = one_path((real_file(out.root.as_str()) ?? copy out.root).as_str());
    val top = meta.get("workspace_root").as_str();
    if (top) {
        bolt_from(out, fmt("{}/bolt.lock", one_path(top)));
    }
    val pkgs = meta.get("packages");
    for (k) in 0..pkgs.len() {
        val p = pkgs.at(k);
        val name = p.get("name").as_str() ?? "";
        // a library directory must be inside its package (next to its bolt.toml): a crafted
        // manifest can't send the server walking the disk, or stand in for std
        val manifest_s = opened_path(p.get("manifest_path").as_str() ?? "", real.as_str(), out.root.as_str());
        val manifest = manifest_s.as_str();
        var home = manifest.len;
        while (home > 0 && manifest[home - 1] != '/') {
            home -= 1;
        }
        if (name.len == 0 || name == "std" || home == 0) {
            continue;
        }
        val own = manifest == toml.as_str();
        if (!own) {
            bolt_from(out, S(manifest));
        }
        val ts = p.get("targets");
        for (j) in 0..ts.len() {
            val t = ts.at(j);
            val dir_s = opened_path(t.get("src_path").as_str() ?? "", real.as_str(), out.root.as_str());
            val dir = dir_s.as_str();
            if (!starts_with(dir, manifest[0..home]) || has_dotdot(dir)) {
                continue;
            }
            if ((t.get("kind").as_str() ?? "") == "lib") {
                put(&out.names, S(name));
                put(&out.dirs, S(dir));
            } else if (own) {
                put(&out.targets, S(dir));
            }
        }
    }
}

// path as bolt names it, but under root (as the editor names that directory) when it's under real
fn opened_path(path: str, real: str, root: str) -> std::string {
    val p = one_path(path);
    if (under(real, p.as_str())) {
        return fmt2("{}{}", S(root), S(p.as_str()[real.len..]));
    }
    return p;
}

// bolt's answer about the package whose bolt.toml is toml: the bolt on PATH, else the one installed
// next to this voltc (code 127 when there's neither, as a shell says it)
fn ask_bolt(toml: str) -> std::process::output {
    val argv: str[] = { "bolt", "metadata", "--offline", "--quiet", "--manifest-path", toml };
    val r = std::process::capture(argv[..], "") catch |e| {
        val exe = std::process::exe_path() ?? S("");
        var home = one_path(exe.as_str());
        while (home.len() > 0 && home.as_str()[home.len() - 1] != '/') {
            home.pop();
        }
        home.append(exe_name("bolt").as_str());
        val beside: str[] = { home.as_str(), "metadata", "--offline", "--quiet", "--manifest-path", toml };
        val near = std::process::capture(beside[..], "") catch |e2| {
            return { code: 127, out: {}, err: S("bolt isn't on PATH, nor next to voltc") };
        };
        return near;
    };
    return r;
}

// bolt had no answer: the client's log says so, once per reason
fn bolt_failed(b: bolt_libs&, why: std::string) -> void {
    if (b.failed.as_str() == why.as_str()) {
        return;
    }
    var m = std::json::object();
    m.set("type", std::json::number(2.0));
    m.set("message", std::json::string(fmt2("no libraries for {} (bolt metadata: {})", copy b.root, copy why).as_str()));
    lsp_notify("window/logMessage", move m);
    b.failed = move why;
}

// a path as the server compares them: / between its parts and an upper-case drive letter on
// Windows (C:\dir\f, an editor's c:/dir/f and bolt's C:/dir/f are one file), as it is elsewhere
fn one_path(p: str) -> std::string {
    comptime if (@cfg("os", "windows")) {
        val q = forward_slashes(p);
        val s = q.as_str();
        if (s.len >= 2 && s[1] == ':' && s[0] >= 'a' && s[0] <= 'z') {
            var out: std::string = {};
            out.push(s[0] - 32);
            out.append(s[1..s.len]);
            return out;
        }
        return q;
    } else {
        return S(p);
    }
}

// add path to s as a file of package pkg (none: the program's own): the editor's text when it's
// open, else what's on disk. One that can't be read is left out (it vanished, or it's unreadable in
// an untrusted repository), where the command line would stop
attach fn add_text(this: lsp_server&, s: sources&, path: str, pkg: str?) -> void {
    var text: std::string = {};
    val d = this.doc_at(path);
    if (d) {
        text = copy d->text;
    } else {
        text = std::fs::read_file(path) catch |e| {
            return;
        };
    }
    put(&s.names, S(path));
    put(&s.texts, move text);
    put(&s.units, { file: @cast<u32>(s.names.len - 1), pkg: pkg });
}

// the open document whose file is path; null when none is
attach fn doc_at(this: lsp_server&, path: str) -> lsp_doc* {
    for (d&) in this.docs.items() {
        if (d.path.as_str() == path) {
            return d;
        }
    }
    return null;
}

// which of s's files path is
fn file_in(s: sources&, path: str) -> u32? {
    for (i) in 0..s.names.len {
        if (s.names.at(i).as_str() == path) {
            return @cast<u32>(i);
        }
    }
    return null;
}

// the .volt files under dir (none when it can't be read; a directory in it that can't is left out,
// where volt_files would stop voltc)
fn volt_files_in(dir: str) -> std::vec<std::string> {
    var out: std::vec<std::string> = {};
    var dirs: std::vec<std::string> = {};
    put(&dirs, S(dir));
    while (dirs.len > 0) {
        val d = dirs.pop() ?? break;
        val names = std::fs::list_dir(d.as_str()) catch |e| {
            continue;
        };
        for (n&) in names.items() {
            val full = fmt2("{}/{}", copy d, copy *n);
            if (std::fs::is_dir(full.as_str())) {
                put(&dirs, move full);
            } else if (ends_with(n.as_str(), ".volt")) {
                put(&out, move full);
            }
        }
    }
    sort_strings(&out);
    return out;
}

// does path climb out anywhere (a /../ part)?
fn has_dotdot(path: str) -> bool {
    var i: usize = 0;
    while (i + 3 <= path.len) {
        if (path[i..i + 3] == "/..") {
            if (i + 3 == path.len || path[i + 3] == '/') {
                return true;
            }
        }
        i += 1;
    }
    return false;
}

// is path under directory dir?
fn under(dir: str, path: str) -> bool {
    return path.len > dir.len && starts_with(path, dir) && (path[dir.len] == '/' || ends_with(dir, "/"));
}

// the directory holding the nearest bolt.toml above path (null: none)
fn package_root(path: str) -> std::string? {
    var i = path.len;
    while (i > 0) {
        i -= 1;
        if (path[i] == '/') {
            val toml = fmt("{}/bolt.toml", S(path[0..i]));
            if (std::fs::exists(toml.as_str())) {
                return S(path[0..i]);
            }
        }
    }
    return null;
}

// the program a file is checked in
struct lsp_program {
    key: std::string;            // what tells it from others: its files' directory, or its one file
    pkg: std::string = {};       // the package the file is part of there: std, a library ("": the program itself)
    root: std::string? = null;   // its bolt package's directory
    files: std::vec<std::string> = {}; // the program's own files
    build: bool = false;         // it's a build file ([build] in bolt.toml): it has package bolt
}

// whether path is a build file of the package at root: bolt.toml names it, and no target has it
fn is_build_file(root: str, path: str) -> bool {
    val toml = std::fs::read_file(fmt("{}/bolt.toml", S(root)).as_str()) catch return false;
    return under(root, path) && toml.as_str().contains(fmt("\"{}\"", S(path[root.len + 1..])).as_str());
}

// the directory of package bolt, the API build files use: $BOLT_API, else where it's kept next to
// std (in a checkout, or installed)
attach fn bolt_api(this: lsp_server&) -> std::string? {
    val chosen = std::process::env("BOLT_API");
    if (chosen) {
        return one_path(chosen);
    }
    if (this.std_dir == null) {
        return null;
    }
    var home = copy this.std_dir.value;
    while (home.len() > 0 && home.as_str()[home.len() - 1] != '/') {
        home.pop();
    }
    home.append("bolt");
    val api = fmt("{}/api", copy home);
    if (std::fs::is_dir(api.as_str())) {
        return api;
    }
    if (std::fs::is_dir(home.as_str())) {
        return home;
    }
    return null;
}

// the program of the file at path: std itself; a library its bolt package can use; else the bolt
// target it's a source of (or, when bolt doesn't answer, the package's src/ directory); else the
// file alone
attach fn program_of(this: lsp_server&, path: str) -> lsp_program {
    if (this.in_std(path)) {
        return { key: S("std"), pkg: S("std"), root: package_root(path) };
    }
    val root_s = package_root(path) ?? return { key: S(path) };
    val root = root_s.as_str();
    val libs = this.libs_for(root);
    for (k) in 0..libs.dirs.len {
        if (under(libs.dirs.at(k).as_str(), path)) {
            return { key: fmt2("{} {}", S(root), copy *libs.dirs.at(k)), pkg: copy *libs.names.at(k), root: S(root) };
        }
    }
    // the target whose directory is nearest (one that names the file itself is that file alone)
    var dir: str = "";
    if (libs.answered) {
        for (t&) in libs.targets.items() {
            if (t.as_str() == path) {
                return { key: S(path), root: S(root) };
            }
            if (under(t.as_str(), path) && t.len() > dir.len) {
                dir = t.as_str();
            }
        }
    }
    val src = fmt("{}/src", S(root));
    if (!libs.answered && under(src.as_str(), path)) {
        dir = src.as_str();
    }
    if (dir.len == 0) {
        return { key: S(path), root: S(root), build: is_build_file(root, path) };
    }
    return { key: S(dir), root: S(root), files: volt_files_in(dir) };
}

// reads messages from stdin
struct lsp_reader {
    buf: std::string = {};
    queue: std::vec<std::json::value> = {}; // whole messages read and not yet handled, oldest first
    ended: bool = false;
}

// one read of stdin (waiting for input when there's none), its whole messages put in the queue
attach fn read(this: lsp_reader&) -> void {
    var chunk: u8[65536];
    var n = read_stdin(&chunk[0], 65536);
    while (n < 0 && std::process::interrupted()) {
        n = read_stdin(&chunk[0], 65536);
    }
    if (n <= 0) {
        this.ended = true;
        return;
    }
    this.buf.append(@cast<str>(@slice(&chunk[0], @cast<usize>(n))));
    var from: usize = 0;
    loop {
        val b = this.buf.as_str()[from..];
        // the headers end at an empty line
        val h = b.find("\r\n\r\n") ?? break;
        val body = h + 4;
        val len = content_length(b[0..h]);
        if (b.len - body < len) {
            break;
        }
        this.take(b[body..body + len]);
        from += body + len;
    }
    if (from > 0) {
        this.buf = S(this.buf.as_str()[from..]);
    }
}

// a message's body: into the queue when it's a JSON object, refused when it isn't
attach fn take(this: lsp_reader&, body: str) -> void {
    val none = std::json::value::NULL; // the id of a message that has none to read
    val msg = std::json::parse(body) catch |e| {
        lsp_refuse(&none, -32700.0, "the message isn't JSON");
        return;
    };
    match (msg) {
        .OBJ(ms&) => {},
        default => {
            lsp_refuse(&none, -32600.0, "the message isn't a JSON-RPC object");
            return;
        },
    }
    put(&this.queue, move msg);
}

// the next message; null when the input ends
attach fn next(this: lsp_reader&) -> std::json::value? {
    while (this.queue.len == 0) {
        if (this.ended) {
            return null;
        }
        this.read();
    }
    return this.queue.remove(0);
}

// is there more to handle first? (typing sends a change per key: checking waits for the last)
attach fn pending(this: lsp_reader&) -> bool {
    while (!this.ended && stdin_ready()) {
        this.read();
    }
    return this.queue.len > 0 || this.buf.len() > 0 || this.ended;
}

// whether nothing comes in for ns nanoseconds (at most a fifth of a second)
attach fn quiet(this: lsp_reader&, ns: i64) -> bool {
    val start = std::time::now();
    loop {
        if (this.pending()) {
            return false;
        }
        val waited = start.elapsed().as_nanos();
        if (waited >= ns || waited >= 200000000) {
            return true;
        }
        std::time::sleep(std::time::millis(5));
    }
}

// why the request id about the document at uri needs no answer worked out: the client canceled it,
// or changed the document again, in a message that's already here (an LSP error code; null: it does)
attach fn overtaken(this: lsp_reader&, id: std::json::value&, uri: str) -> f64? {
    this.pending();
    for (m&) in this.queue.items() {
        val method = m.get("method").as_str() ?? "";
        if (method == "$/cancelRequest" && same_id(m.get("params").get("id"), id)) {
            return -32800.0; // RequestCancelled
        }
        if (method == "textDocument/didChange" && (m.get("params").get("textDocument").get("uri").as_str() ?? "") == uri) {
            return -32801.0; // ContentModified
        }
    }
    return null;
}

fn same_id(a: std::json::value&, b: std::json::value&) -> bool {
    return !a.is_null() && a.text().as_str() == b.text().as_str();
}

// the Content-Length in a message's headers (0 without one: the message is skipped)
fn content_length(headers: str) -> usize {
    val key = "content-length:";
    var at: usize = 0;
    while (at + key.len <= headers.len) {
        // at a line's start, in any case
        var same = at == 0 || headers[at - 1] == '\n';
        for (i) in 0..key.len {
            val c = headers[at + i];
            same = same && (c == key[i] || (c >= 'A' && c <= 'Z' && c + 32 == key[i]));
        }
        if (same) {
            var n: usize = 0;
            for (c) in headers[at + key.len..].trim_start() {
                if (!is_digit(c) || n > 1000000000) {
                    break;
                }
                n = n * 10 + @cast<usize>(c - '0');
            }
            return n;
        }
        at += 1;
    }
    return 0;
}

fn lsp_send(msg: std::json::value&) -> void {
    val body = msg.text();
    var out = S("Content-Length: ");
    out.append_uint(@cast<u64>(body.len()));
    out.append("\r\n\r\n");
    out.append(body.as_str());
    val s = out.as_str();
    var done: usize = 0;
    while (done < s.len) {
        val n = write_stdout(@cast<u8*>(s[done..s.len].ptr), s.len - done);
        if (n < 0 && std::process::interrupted()) {
            continue;
        }
        if (n <= 0) {
            std::process::exit(1);
        }
        done += @cast<usize>(n);
    }
}

// a response to id
fn lsp_reply(id: std::json::value&, result: std::json::value) -> void {
    var m = std::json::object();
    m.set("jsonrpc", std::json::string("2.0"));
    m.set("id", copy *id);
    m.set("result", move result);
    lsp_send(&m);
}

// an error in answer to id (null: a message whose id couldn't be read)
fn lsp_refuse(id: std::json::value&, code: f64, why: str) -> void {
    var e = std::json::object();
    e.set("code", std::json::number(code));
    e.set("message", std::json::string(why));
    var m = std::json::object();
    m.set("jsonrpc", std::json::string("2.0"));
    m.set("id", copy *id);
    m.set("error", move e);
    lsp_send(&m);
}

fn lsp_notify(method: str, params: std::json::value) -> void {
    var m = std::json::object();
    m.set("jsonrpc", std::json::string("2.0"));
    m.set("method", std::json::string(method));
    m.set("params", move params);
    lsp_send(&m);
}

fn lsp_capabilities() -> std::json::value {
    var caps = std::json::object();
    var sync = std::json::object();
    sync.set("openClose", std::json::value::BOOL(true));
    sync.set("change", std::json::number(2.0)); // edits (a whole text is taken too)
    caps.set("textDocumentSync", move sync);
    caps.set("positionEncoding", std::json::string("utf-16"));
    caps.set("hoverProvider", std::json::value::BOOL(true));
    caps.set("definitionProvider", std::json::value::BOOL(true));
    caps.set("referencesProvider", std::json::value::BOOL(true));
    caps.set("documentSymbolProvider", std::json::value::BOOL(true));
    var trig = std::json::array();
    trig.add(std::json::string("."));
    trig.add(std::json::string(">")); // p->
    trig.add(std::json::string(":"));
    trig.add(std::json::string("@"));
    var comp = std::json::object();
    comp.set("triggerCharacters", move trig);
    caps.set("completionProvider", move comp);
    var sig_trig = std::json::array();
    sig_trig.add(std::json::string("("));
    sig_trig.add(std::json::string(","));
    var sig = std::json::object();
    sig.set("triggerCharacters", move sig_trig);
    caps.set("signatureHelpProvider", move sig);
    lsp_inline_capabilities(&caps);
    var info = std::json::object();
    info.set("name", std::json::string("voltc"));
    var r = std::json::object();
    r.set("capabilities", move caps);
    r.set("serverInfo", move info);
    return r;
}

// `voltc lsp`: serve until exit (or the end of the input)
fn lsp_main(std_dir: std::string?) -> i32 {
    var srv: lsp_server = {};
    if (std_dir) {
        srv.std_dir = whole_path(std_dir.as_str());
    }
    var r: lsp_reader = {};
    loop {
        val msg = r.next() ?? break;
        if (srv.handle(&msg, &r)) {
            break;
        }
        // nothing else to do: check what changed, stopping when something comes in. A completion
        // comes right after the edit it's about, and would wait for a check begun in between: so
        // when checks take long, not at once
        while (srv.unchecked() != null && r.quiet(srv.took / 2)) {
            srv.settle(srv.unchecked() ?? break);
        }
    }
    if (srv.down) {
        return 0;
    }
    return 1;
}

// path from the root, as documents' URIs give theirs (the working directory's when it's relative)
fn whole_path(path: str) -> std::string {
    var p = one_path(path);
    while (p.len() > 1 && ends_with(p.as_str(), "/")) {
        p.pop();
    }
    val s = p.as_str();
    if (starts_with(s, "/") || (s.len > 1 && s[1] == ':')) {
        return p;
    }
    return real_file(s) ?? copy p;
}

// the index of the document at uri; null when it isn't open
attach fn doc_index(this: lsp_server&, uri: str) -> usize? {
    for (i) in 0..this.docs.len {
        if (this.docs.at(i).uri.as_str() == uri) {
            return i;
        }
    }
    return null;
}

// the URI a request's params name
fn doc_uri(params: std::json::value&) -> str {
    return params.get("textDocument").get("uri").as_str() ?? "";
}

// the open document a request's params name; null when it isn't open
attach fn find_doc(this: lsp_server&, params: std::json::value&) -> lsp_doc* {
    val i = this.doc_index(doc_uri(params)) ?? return null;
    return this.docs.at(i);
}

// the document a request's params name, with its last check; null when it has none
attach fn checked_doc(this: lsp_server&, params: std::json::value&) -> lsp_doc* {
    val d = this.find_doc(params) ?? return null;
    if (d.chk == null) {
        return null;
    }
    return d;
}

// handle one message; true when it's exit
attach fn handle(this: lsp_server&, msg: std::json::value&, r: lsp_reader&) -> bool {
    val method = msg.get("method").as_str() ?? return false; // a response (to watch_files)
    val params = msg.get("params");
    if (!msg.has("id")) {
        if (method == "exit") {
            return true;
        }
        if (this.begun && !this.down) {
            this.notified(method, params);
        }
        return false;
    }
    val id = msg.get("id");
    if (method == "initialize" && !this.begun) {
        this.begun = true;
        this.read_options(params.get("initializationOptions"));
        this.watch = params.get("capabilities").get("workspace").get("didChangeWatchedFiles").get("dynamicRegistration").as_bool() ?? false;
        lsp_reply(id, lsp_capabilities());
    } else if (!this.begun) {
        lsp_refuse(id, -32002.0, "the server isn't initialized");
    } else if (this.down || method == "initialize") {
        lsp_refuse(id, -32600.0, "the server is initialized once and answers nothing after shutdown");
    } else if (method == "shutdown") {
        this.down = true;
        lsp_reply(id, std::json::value::NULL);
    } else {
        this.answer(method, id, params, r);
    }
    return false;
}

// a notification
attach fn notified(this: lsp_server&, method: str, params: std::json::value&) -> void {
    val uri = doc_uri(params);
    if (method == "initialized") {
        if (this.watch) {
            watch_files();
        }
    } else if (method == "textDocument/didOpen") {
        val text = params.get("textDocument").get("text").as_str() ?? "";
        this.edited(this.open_doc(uri), S(text));
    } else if (method == "textDocument/didChange") {
        val i = this.open_doc(uri);
        var text = copy this.docs.at(i).text;
        val changes = params.get("contentChanges");
        for (k) in 0..changes.len() {
            val ch = changes.at(k);
            val new = ch.get("text").as_str() ?? continue;
            // the range replaced, in the text the changes before it left; none: the whole text
            if (!ch.has("range")) {
                text = S(new);
                continue;
            }
            val lines = lines_of(text.as_str());
            val lo = lines.offset(ch.get("range").get("start"));
            var hi = lines.offset(ch.get("range").get("end"));
            if (hi < lo) {
                hi = lo;
            }
            var next = S(text.as_str()[0..lo]);
            next.append(new);
            next.append(text.as_str()[hi..]);
            text = move next;
        }
        this.edited(i, move text);
    } else if (method == "textDocument/didClose") {
        val i = this.doc_index(uri) ?? return;
        val d = this.docs.remove(i);
        // its unsaved changes are gone: the file's text counts again
        val disk = std::fs::read_file(d.path.as_str()) catch S("");
        this.file_changed(d.path.as_str(), disk.as_str());
        this.drop_check(d.key.as_str());
        publish(uri, std::json::array());
    } else if (method == "workspace/didChangeWatchedFiles") {
        val changes = params.get("changes");
        for (k) in 0..changes.len() {
            this.watched(uri_path(changes.at(k).get("uri").as_str() ?? "").as_str());
        }
    }
}

// ask the client to say when a source or a manifest changes outside the editor (git checkout, a
// generator, bolt fetch)
fn watch_files() -> void {
    val names: str[3] = { "**/*.volt", "**/bolt.toml", "**/bolt.lock" };
    var globs = std::json::array();
    for (g) in names {
        var w = std::json::object();
        w.set("globPattern", std::json::string(g));
        globs.add(move w);
    }
    var opts = std::json::object();
    opts.set("watchers", move globs);
    var reg = std::json::object();
    reg.set("id", std::json::string("volt-files"));
    reg.set("method", std::json::string("workspace/didChangeWatchedFiles"));
    reg.set("registerOptions", move opts);
    var regs = std::json::array();
    regs.add(move reg);
    var params = std::json::object();
    params.set("registrations", move regs);
    var m = std::json::object();
    m.set("jsonrpc", std::json::string("2.0"));
    m.set("id", std::json::string("volt-files"));
    m.set("method", std::json::string("client/registerCapability"));
    m.set("params", move params);
    lsp_send(&m);
}

// the document at uri, added when it isn't open: its index
attach fn open_doc(this: lsp_server&, uri: str) -> usize {
    val have = this.doc_index(uri);
    if (have) {
        return have;
    }
    val path = this.std_path(uri_path(uri).as_str());
    val prog = this.program_of(path.as_str());
    put(&this.docs, { uri: S(uri), path: copy path, key: copy prog.key });
    return this.docs.len - 1;
}

// document i has a new text
attach fn edited(this: lsp_server&, i: usize, text: std::string) -> void {
    val d = this.docs.at(i);
    d.text = move text;
    d.dirty = true;
    this.file_changed(d.path.as_str(), d.text.as_str());
}

// the file at path (open or not) is text now: every checked program that has it with another text
// is checked again
attach fn file_changed(this: lsp_server&, path: str, text: str) -> void {
    for (d&) in this.docs.items() {
        if (d.src != null && d.path.as_str() != path) {
            val f = file_in(&*d.src, path) ?? continue;
            if (d.src->texts.at(@cast<usize>(f)).as_str() != text) {
                d.stale = true;
            }
        }
    }
}

// something changed the file at path on disk
attach fn watched(this: lsp_server&, path: str) -> void {
    if (ends_with(path, "/bolt.toml") || ends_with(path, "/bolt.lock")) {
        for (d&) in this.docs.items() {
            d.stale = true;
        }
        return;
    }
    if (this.doc_at(path) != null) {
        return; // the editor's text counts
    }
    // a program that has the file (changed or gone), or whose directories it's new in
    val text = std::fs::read_file(path) catch S("");
    this.file_changed(path, text.as_str());
    val prog = this.program_of(path);
    for (d&) in this.docs.items() {
        if (d.key.as_str() == prog.key.as_str() && d.src != null && file_in(&*d.src, path) == null) {
            d.stale = true;
        }
    }
}

// forget the check of the program key when none of its documents is open
attach fn drop_check(this: lsp_server&, key: str) -> void {
    for (d&) in this.docs.items() {
        if (d.key.as_str() == key) {
            return;
        }
    }
    this.forget_check(key);
}

attach fn forget_check(this: lsp_server&, key: str) -> void {
    for (i) in 0..this.checks.len {
        if (this.checks.at(i).key.as_str() == key) {
            this.checks.remove(i);
            return;
        }
    }
}

// answer request id
attach fn answer(this: lsp_server&, method: str, id: std::json::value&, params: std::json::value&, r: lsp_reader&) -> void {
    // the outline and folding read the text alone. Completion and signature help are asked for at
    // every key: an older check does. The others are about the text as it is, checked first; unless
    // it's about to change
    val unchecked = method == "textDocument/documentSymbol" || method == "textDocument/foldingRange";
    val quick = method == "textDocument/completion" || method == "textDocument/signatureHelp";
    val i = this.doc_index(doc_uri(params));
    if (i) {
        val d = this.docs.at(i);
        if ((d.dirty || d.stale) && !unchecked && (!quick || d.chk == null)) {
            val code = r.overtaken(id, d.uri.as_str());
            if (code) {
                lsp_refuse(id, code, "canceled, or the document changed again");
                return;
            }
            this.settle(i);
        }
    }
    if (method == "textDocument/hover") {
        lsp_reply(id, this.hover(params));
    } else if (method == "textDocument/definition") {
        lsp_reply(id, this.definition(params));
    } else if (method == "textDocument/references") {
        lsp_reply(id, this.references(params));
    } else if (method == "textDocument/documentSymbol") {
        lsp_reply(id, this.symbols(params));
    } else if (method == "textDocument/completion") {
        lsp_reply(id, this.complete(params));
    } else if (method == "textDocument/signatureHelp") {
        lsp_reply(id, this.signature(params));
    } else if (method == "volt/expand") {
        lsp_reply(id, this.expand(params));
    } else if (!this.inline_request(method, id, params)) {
        lsp_refuse(id, -32601.0, fmt("{}: method not found", S(method)).as_str());
    }
}

// a document to check: an edited one first; null when none needs it
attach fn unchecked(this: lsp_server&) -> usize? {
    var at: usize? = null;
    for (i) in 0..this.docs.len {
        if (this.docs.at(i).dirty) {
            return i;
        }
        if (this.docs.at(i).stale) {
            at = i;
        }
    }
    return at;
}

// check document i's program when it needs it
attach fn settle(this: lsp_server&, i: usize) -> void {
    val d = this.docs.at(i);
    if ((d.dirty || d.stale) && !this.joins(i)) {
        val start = std::time::now();
        this.check_program(i);
        this.took = start.elapsed().as_nanos();
    }
}

// is path one of std's files (under the std directory)?
attach fn in_std(this: lsp_server&, path: str) -> bool {
    return this.std_dir != null && under(this.std_dir.value.as_str(), path);
}

// path, as the std directory names it when it's one of std's files reached another way (a link)
attach fn std_path(this: lsp_server&, path: str) -> std::string {
    if (this.std_dir == null || this.in_std(path)) {
        return S(path);
    }
    val dir = this.std_dir.value.as_str();
    val real_dir = real_file(dir) ?? return S(path);
    val real = real_file(path) ?? return S(path);
    if (!under(real_dir.as_str(), real.as_str())) {
        return S(path);
    }
    return fmt2("{}{}", S(dir), S(real.as_str()[real_dir.len()..]));
}

// the last check of the program key
attach fn check_of(this: lsp_server&, key: str) -> lsp_check* {
    for (k&) in this.checks.items() {
        if (k.key.as_str() == key) {
            return k;
        }
    }
    return null;
}

// d shows check k, where its file is f
fn show_check(d: lsp_doc&, k: lsp_check&, f: u32) -> void {
    d.chk = &*k.chk;
    d.src = &*k.src;
    d.file = f;
}

// a document just opened whose program was checked with the text it has: that check is its own too
attach fn joins(this: lsp_server&, i: usize) -> bool {
    val d = this.docs.at(i);
    if (d.chk != null || d.stale) {
        return false;
    }
    for (o&) in this.docs.items() {
        if (o.key.as_str() == d.key.as_str() && o.uri.as_str() != d.uri.as_str() && (o.dirty || o.stale)) {
            return false;
        }
    }
    val kp = this.check_of(d.key.as_str());
    if (kp == null) {
        return false;
    }
    val k = &*kp;
    val f = file_in(&*k.src, d.path.as_str()) ?? return false;
    if (k.partial || k.src.texts.at(@cast<usize>(f)).as_str() != d.text.as_str()) {
        return false;
    }
    show_check(d, k, f);
    val diags = all_diags(&*k.chk);
    this.report(i, f, &k.src.files, &diags);
    return true;
}

// Check document i's program: std, the libraries its bolt package can use (bolt metadata) and the
// program's files, open documents as the editor has them; then publish what it says about each open
// one. The check is kept when everything parsed
attach fn check_program(this: lsp_server&, i: usize) -> void {
    val prog = this.program_of(this.docs.at(i).path.as_str());
    if (prog.key.as_str() != this.docs.at(i).key.as_str()) {
        val old = copy this.docs.at(i).key; // (a bolt.toml changed)
        this.docs.at(i).key = copy prog.key;
        this.docs.at(i).chk = null;
        this.docs.at(i).src = null;
        this.drop_check(old.as_str());
    }
    var sb = bx<sources>({});
    val s = &*sb;
    // a file of std or of a library is that package's own (std's @intrinsic attributes are std's to
    // use), not a program's
    if (this.std_dir != null) {
        for (f&) in volt_files_in(this.std_dir.value.as_str()).items() {
            this.add_text(s, f.as_str(), "std");
        }
    }
    if (prog.root) {
        val libs = this.libs_for(prog.root.as_str());
        for (k) in 0..libs.names.len {
            put(&s.pkg_names, copy *libs.names.at(k));
            val name = s.pkg_names.at(k).as_str(); // outlives a bolt.toml change
            for (f&) in volt_files_in(libs.dirs.at(k).as_str()).items() {
                this.add_text(s, f.as_str(), name);
            }
        }
    }
    if (prog.build) {
        val api = this.bolt_api();
        if (api) {
            for (f&) in volt_files_in(api.as_str()).items() {
                this.add_text(s, f.as_str(), "bolt");
            }
        }
    }
    for (f&) in prog.files.items() {
        this.add_text(s, f.as_str(), null);
    }
    // the open ones that aren't on disk (yet), or alone
    put(&s.pkg_names, copy prog.pkg);
    var own: str? = null;
    if (prog.pkg.len() > 0) {
        own = s.pkg_names.at(s.pkg_names.len - 1).as_str();
    }
    for (d&) in this.docs.items() {
        if (d.key.as_str() == prog.key.as_str() && file_in(s, d.path.as_str()) == null) {
            this.add_text(s, d.path.as_str(), own);
        }
    }
    for (f) in 0..s.names.len {
        put(&s.files, { name: s.names.at(f).as_str(), text: s.texts.at(f).as_str() });
    }
    s.test_mode = 2; // test blocks are checked as plain fns
    val bad = parse_sources(s);
    if (bad.len > 0 && this.keep_check(prog.key.as_str())) {
        this.report_program(prog.key.as_str(), s, &bad, true);
        return;
    }
    // (the check this one replaces goes first: both at once would be twice the memory)
    val key = prog.key.as_str();
    for (d&) in this.docs.items() {
        if (d.key.as_str() == key) {
            d.chk = null;
            d.src = null;
        }
    }
    this.forget_check(key);
    // with no check of the program that parsed (a document opened mid-edit), as much of it as
    // parses is checked (the parser picks up at the next item), again at each edit until it all does,
    // for hover and the rest; reporting only the parse errors: the others may come from what was left
    // out
    var o: opts = { lsp: true };
    for (u&) in s.units.items() {
        if (u.pkg) {
            put(&o.pkg_files, { file: u.file, pkg: u.pkg });
        }
    }
    var chk = compile_rounds(&s.files, &s.asts, move o);
    chk.lsp_generic_bodies();
    var diags = copy bad;
    if (bad.len == 0) {
        diags = all_diags(&*chk);
    }
    val now: lsp_check = { key: S(key), chk: move chk, src: move sb, partial: bad.len > 0 };
    for (d&) in this.docs.items() {
        if (d.key.as_str() == key) {
            show_check(d, &now, file_in(s, d.path.as_str()) ?? 0);
        }
    }
    put(&this.checks, move now);
    this.report_program(key, s, &diags, bad.len > 0);
}

// whether the program key's last check stays while something in it doesn't parse: it was of the
// whole program, and has every open document
attach fn keep_check(this: lsp_server&, key: str) -> bool {
    val kp = this.check_of(key);
    if (kp == null) {
        return false;
    }
    val k = &*kp;
    if (k.partial) {
        return false;
    }
    for (d&) in this.docs.items() {
        if (d.key.as_str() == key && d.chk == null) {
            show_check(d, k, file_in(&*k.src, d.path.as_str()) ?? return false);
        }
    }
    return true;
}

// what the check of program key found, for each of its open documents. While something doesn't
// parse (broken), diags are the parse errors: a document without one says at its top which other
// file has it, unless that one is open too (it shows there), when what this document has stays
attach fn report_program(this: lsp_server&, key: str, s: sources&, diags: std::vec<diag>&, broken: bool) -> void {
    for (i) in 0..this.docs.len {
        val d = this.docs.at(i);
        if (d.key.as_str() != key) {
            continue;
        }
        val f = file_in(s, d.path.as_str()) ?? continue;
        var mine = false;
        for (x&) in diags.items() {
            mine = mine || x.span.file == f;
        }
        if (broken && !mine) {
            val first = diags.at(0);
            val other = s.names.at(@cast<usize>(first.span.file)).as_str();
            if (!d.dirty && this.doc_at(other) != null) {
                d.stale = false;
                continue;
            }
            var said = copy *first;
            said.msg = fmt2("{} doesn't parse: {}", S(other), copy first.msg);
            said.span = { file: f };
            said.fixes = {};
            var only: std::vec<diag> = {};
            put(&only, move said);
            this.report(i, f, &s.files, &only);
        } else {
            this.report(i, f, &s.files, diags);
        }
    }
}

// publish what diags say about document i, which is file f of files. Only when it changed, for a
// document that itself didn't
attach fn report(this: lsp_server&, i: usize, f: u32, files: std::vec<source_file>&, diags: std::vec<diag>&) -> void {
    val doc = this.docs.at(i);
    var places = this.places(files);
    var list = std::json::array();
    for (d&) in diags.items() {
        if (d.span.file != f) {
            continue;
        }
        var o = std::json::object();
        o.set("range", places.of(f).lines.range(d.span));
        var sev = 1.0;
        if (d.warning) {
            sev = 2.0;
        }
        o.set("severity", std::json::number(sev));
        o.set("source", std::json::string("voltc"));
        var m = copy d.msg;
        for (n&) in d.notes.items() {
            m.push('\n');
            m.append(n.as_str());
        }
        o.set("message", std::json::string(m.as_str()));
        if (d.fixes.len > 0) {
            var data = std::json::object();
            data.set("fixes", fixes_json(&places, d));
            o.set("data", move data);
        }
        list.add(move o);
    }
    val text = list.text();
    if (doc.dirty || doc.published.as_str() != text.as_str()) {
        publish(doc.uri.as_str(), move list);
        doc.published = move text;
    }
    doc.dirty = false;
    doc.stale = false;
}

fn publish(uri: str, list: std::json::value) -> void {
    var p = std::json::object();
    p.set("uri", std::json::string(uri));
    p.set("diagnostics", move list);
    lsp_notify("textDocument/publishDiagnostics", move p);
}

// ---------- where things are, for the client ----------

// one source file of a check: its URI (the client's own, when it's open) and its lines. A file open
// with another text than was checked (it doesn't parse yet) is that text's lines, and how places in
// the checked one moved
struct lsp_place {
    file: u32;
    uri: std::string;
    lines: lsp_text;
    shift: lsp_shift;
}

// the files of a check as the client sees them, each looked up once per request
struct lsp_places {
    srv: lsp_server&;
    files: std::vec<source_file>&;
    seen: std::vec<lsp_place> = {};
}

attach fn places(this: lsp_server&, files: std::vec<source_file>&) -> lsp_places {
    return { srv: this, files: files };
}

attach fn of(this: lsp_places&, file: u32) -> lsp_place& {
    for (i) in 0..this.seen.len {
        if (this.seen.at(i).file == file) {
            return this.seen.at(i);
        }
    }
    val f = this.files.at(@cast<usize>(file));
    val d = this.srv.doc_at(f.name);
    if (d) {
        val text = d->text.as_str();
        put(&this.seen, { file: file, uri: copy d->uri, lines: lines_of(text), shift: shift_of(f.text, text) });
    } else {
        put(&this.seen, { file: file, uri: path_uri(f.name), lines: lines_of(f.text), shift: { head: f.text.len, tail: 0, from: f.text.len, to: f.text.len } });
    }
    return this.seen.at(this.seen.len - 1);
}

// span s of the checked text as an LSP range; null when that part has been edited since
attach fn range(this: lsp_places&, s: span) -> std::json::value? {
    val p = this.of(s.file);
    val now = p.shift.moved_span(s) ?? return null;
    return p.lines.range(now);
}

// span s as an LSP location; null when that part has been edited since
attach fn location(this: lsp_places&, s: span) -> std::json::value? {
    if (@cast<usize>(s.file) >= this.files.len) {
        return null;
    }
    var r = this.range(s) ?? return null;
    var l = std::json::object();
    l.set("uri", std::json::string(this.of(s.file).uri.as_str()));
    l.set("range", move r);
    return l;
}

// lex and parse every source (a package's files wrapped in its namespace); every error, in order
// (a lexer error stops its file, a parse error its item)
fn parse_sources(s: sources&) -> std::vec<diag> {
    var errors: std::vec<diag> = {};
    var lexed: std::vec<bool> = {};
    for (i) in 0..s.files.len {
        val t = lex(s.files.at(i).text, @cast<u32>(i)) catch |e| {
            put(&errors, err_diag(&e));
            put(&s.toks, {});
            put(&lexed, false);
            continue;
        };
        put(&s.toks, move t);
        put(&lexed, true);
    }
    var names: std::map<str, bool> = {};
    for (t&) in s.toks.items() {
        collect_generic_names(t, &names);
    }
    for (i) in 0..s.toks.len {
        // a file that fails keeps its place in s.asts (empty), so indexes still match s.files
        if (!*lexed.at(i)) {
            put(&s.asts, {});
            continue;
        }
        var p: parser = { src: s.files.at(i).text, toks: s.toks.at(i), pos: 0, generics: &names };
        // (a file with errors keeps the items that parsed, which the language server checks when no
        // check of the document parsed before)
        val items = p.items(false);
        for (d&) in p.errors.items() {
            put(&errors, copy *d);
        }
        val u = s.units.at(i);
        if (u.pkg) {
            var wrapped: std::vec<item> = {};
            var path: std::vec<str> = {};
            put(&path, u.pkg);
            put(&wrapped, { kind: item_kind::NAMESPACE(move path, move items), span: { file: u.file }, attrs: {}, vis: vis::PUBLIC, generics: {} });
            put(&s.asts, move wrapped);
        } else {
            put(&s.asts, move items);
        }
    }
    for (d&) in test_items(s).items() {
        put(&errors, copy *d);
    }
    sort_diags(&errors);
    return errors;
}

// test blocks (fns the parser makes from `test "name" { }`, named in a @test attribute): left out
// (s.test_mode 0), run instead of main from a main written here over std::testing::run_main (1:
// --test, the program's own tests and --test-pkg packages'), or kept as plain fns (2: the language
// server)
fn test_items(s: sources&) -> std::vec<diag> {
    var found: std::vec<std::string> = {}; // the generated main's `{ name: "...", body: path },`s
    for (i) in 0..s.asts.len {
        var own = false;
        if (i < s.units.len) {
            val pkg = s.units.at(i).pkg;
            own = pkg == null;
            for (t&) in s.test_pkgs.items() {
                if (pkg != null && (pkg ?? "") == *t) {
                    own = true;
                }
            }
        }
        keep_tests(s.asts.at(i), S(""), s.test_mode != 0 && own, s.test_mode == 1 && own, &s.test_names, &found);
    }
    if (s.test_mode != 1) {
        return {};
    }
    var src = S("fn main() -> i32 {\n    val tests: std::testing::test[");
    src.append_uint(@cast<u64>(found.len));
    src.append("] = {");
    for (f&) in found.items() {
        src.append(f.as_str());
    }
    src.append(" };\n    return std::testing::run_main(tests[..]);\n}\n");
    return add_source(s, "<tests>", move src);
}

// takes the tests out of items, or (keep) names them __test<n> (into names), public (the generated
// main calls a package's) and without their @test attribute, and (drop_main) takes main out; each
// kept test's entry for the generated main into found
fn keep_tests(items: std::vec<item>&, prefix: std::string, keep: bool, drop_main: bool, names: std::vec<std::string>&, found: std::vec<std::string>&) -> void {
    var rev: std::vec<item> = {};
    loop {
        var it = items.pop() ?? break;
        put(&rev, move it);
    }
    loop {
        var it = rev.pop() ?? break;
        var out = true;
        val label = test_label(&it.attrs);
        match (it.kind) {
            .FN(f&) => {
                if (label != null) {
                    out = keep;
                    if (keep) {
                        var n = S("__test");
                        n.append_uint(@cast<u64>(names.len + 1));
                        put(names, move n);
                        f.name = names.at(names.len - 1).as_str();
                        var e = S(" { name: \"");
                        escape_label(label ?? "", &e);
                        e.append("\", body: ");
                        e.append(prefix.as_str());
                        e.append(f.name);
                        e.append(" },");
                        put(found, move e);
                    }
                } else if (drop_main && prefix.len() == 0 && f.name == "main") {
                    out = false;
                }
            },
            .NAMESPACE(p&, inner&) => {
                var sub = copy prefix;
                for (seg&) in p.items() {
                    sub.append(*seg);
                    sub.append("::");
                }
                keep_tests(inner, move sub, keep, drop_main, names, found);
            },
            default => {},
        }
        if (out) {
            if (label != null) {
                it.attrs = {};
                it.vis = vis::PUBLIC;
            }
            put(items, move it);
        }
    }
}

// a @test attribute's name, if attrs has one
fn test_label(attrs: std::vec<expr>&) -> str? {
    for (a&) in attrs.items() {
        match (a.kind) {
            .BUILTIN(n, g&, args&) => {
                if (n != "test") {
                    continue;
                }
                val al = ptr_of(args) ?? continue;
                if (al.len > 0) {
                    match (*al.at(0)) {
                        .EXPR(e&) => {
                            match (e.kind) {
                                .STR(text&) => { return text.as_str(); },
                                default => {},
                            }
                        },
                        default => {},
                    }
                }
            },
            default => {},
        }
    }
    return null;
}

// a test's name as the inside of a Volt string literal
fn escape_label(s: str, out: std::string&) -> void {
    val hex = "0123456789abcdef";
    for (c) in s {
        if (c == '"' || c == '\\') {
            out.push('\\');
            out.push(c);
        } else if (c >= 0x20 && c < 0x7f) {
            out.push(c);
        } else {
            out.append("\\x");
            out.push(hex[c >> 4]);
            out.push(hex[c & 15]);
        }
    }
}

// one more file of the program, written here (name: what errors in it say): lexed and parsed like
// the others
fn add_source(s: sources&, name: str, text: std::string) -> std::vec<diag> {
    var errors: std::vec<diag> = {};
    put(&s.names, S(name));
    put(&s.texts, move text);
    val i = s.names.len - 1;
    put(&s.units, { file: @cast<u32>(i), pkg: null });
    put(&s.files, { name: s.names.at(i).as_str(), text: s.texts.at(i).as_str() });
    val t = lex(s.files.at(i).text, @cast<u32>(i)) catch |e| {
        put(&errors, err_diag(&e));
        return errors;
    };
    put(&s.toks, move t);
    var names: std::map<str, bool> = {};
    var p: parser = { src: s.files.at(i).text, toks: s.toks.at(i), pos: 0, generics: &names };
    val items = p.parse_file() catch |e| {
        for (d&) in p.errors.items() {
            put(&errors, copy *d);
        }
        return errors;
    };
    put(&s.asts, move items);
    return errors;
}

// a request's place in the last check of its document
struct lsp_spot {
    doc: lsp_doc&;
    c: checker&;
    at: usize; // the offset in the text that was checked
}

// where a request's position is in the last check; null when there's none, or the text there has
// been edited since
attach fn spot(this: lsp_server&, params: std::json::value&) -> lsp_spot? {
    val doc = this.checked_doc(params);
    if (doc == null) {
        return null;
    }
    val d = &*doc;
    val c = &*d.chk;
    val now = d.text.as_str();
    val at = shift_of(now, c.files.at(@cast<usize>(d.file)).text).moved(lines_of(now).offset(params.get("position"))) ?? return null;
    return { doc: d, c: c, at: at };
}

// whether span s is one name: what's declared by a C header has its `use` as its place, and what
// a comptime fn or @derive made has theirs
fn is_name(c: checker&, s: span) -> bool {
    if (@cast<usize>(s.file) >= c.files.len || s.hi <= s.lo) {
        return false;
    }
    val text = c.files.at(@cast<usize>(s.file)).text;
    if (@cast<usize>(s.hi) > text.len) {
        return false;
    }
    for (b) in text[@cast<usize>(s.lo)..@cast<usize>(s.hi)] {
        if (!is_word_byte(b)) {
            return false;
        }
    }
    return true;
}

// the name at offset at: the use there, else the declaration there (a use of it names it)
fn ref_at(c: checker&, file: u32, at: usize) -> lsp_ref* {
    var best: lsp_ref* = null;
    for (r&) in c.lsp_refs.items() {
        if (contains(r.at, file, at)) {
            if (best == null || r.at.hi - r.at.lo < best->at.hi - best->at.lo) {
                best = r;
            }
        }
    }
    if (best == null) {
        for (r&) in c.lsp_refs.items() {
            if (contains(r.def, file, at) && is_name(c, r.def)) {
                return r;
            }
        }
    }
    return best;
}

attach fn hover(this: lsp_server&, params: std::json::value&) -> std::json::value {
    val open = this.find_doc(params);
    if (open) {
        // on @name: the builtin's or attribute's signature and what it does
        val text = open->text.as_str();
        val w = word_at(text, 0, lines_of(text).offset(params.get("position")));
        val lo = @cast<usize>(w.lo);
        if (lo > 0 && text[lo - 1] == '@' && w.hi > w.lo && (lo < 2 || !is_word_byte(text[lo - 2]))) {
            val found = find_builtin(text[lo..@cast<usize>(w.hi)]);
            if (found) {
                return markdown(fmt2("```volt\n{}\n```\n{}", S(found.sig), S(found.doc)).as_str());
            }
        }
    }
    val s = this.spot(params) ?? return std::json::value::NULL;
    val c = s.c;
    val file = s.doc.file;
    var label: std::string = {};
    var about: std::string = {}; // the declaration's doc comment, under the code
    val r = ref_at(c, file, s.at);
    if (r) {
        // r points into the checker's references, which type_hover can add to (moving them): what's
        // needed from it, read first
        label = copy r->label;
        val decl = r->decl;
        val ty = r->ty;
        val kind = r->kind;
        if (decl) {
            if (kind == LK_STRUCT || kind == LK_ENUM || kind == LK_INTERFACE) {
                label = c.type_hover(decl);
            }
        }
        if (ty) {
            label = fmt2("{}{}", c.size_note(ty), move label);
        }
        if (decl) {
            about = c.decl_doc(decl);
        }
    } else {
        // a local declared here and never used
        for (l&) in c.lsp_locals.items() {
            if (contains(l.def, file, s.at)) {
                label = fmt2("{}{}: ", c.size_note(l.ty), S(l.name));
                label.append(c.ty_name(l.ty).as_str());
            }
        }
    }
    val exp = expansion_at(c, file, s.at);
    if (label.len() == 0 && exp.len() == 0) {
        return std::json::value::NULL;
    }
    var text: std::string = {};
    if (label.len() > 0) {
        text.append("```volt\n");
        text.append(label.as_str());
        text.append("\n```\n");
    }
    if (about.len() > 0) {
        text.append(about.as_str());
        text.push('\n');
    }
    if (exp.len() > 0) {
        text.append("expands to\n```volt\n");
        text.append(exp.as_str());
        text.append("\n```");
    }
    return markdown(text.as_str());
}

// a hover's result
fn markdown(text: str) -> std::json::value {
    var contents = std::json::object();
    contents.set("kind", std::json::string("markdown"));
    contents.set("value", std::json::string(text));
    var h = std::json::object();
    h.set("contents", move contents);
    return h;
}

// what the comptime code at offset at became: the notes on the innermost span recorded there
// (a generic fn's body has one per instance; the same text shows once)
fn expansion_at(c: checker&, file: u32, at: usize) -> std::string {
    var width: u32? = null;
    for (e&) in c.expansions.items() {
        if (contains(e.at, file, at) && (width == null || e.at.hi - e.at.lo < (width ?? 0))) {
            width = e.at.hi - e.at.lo;
        }
    }
    var out: std::string = {};
    var seen: std::vec<str> = {};
    for (e&) in c.expansions.items() {
        if (contains(e.at, file, at) && e.at.hi - e.at.lo == (width ?? 0)) {
            var dup = false;
            for (s&) in seen.items() {
                if (*s == e.text.as_str()) {
                    dup = true;
                }
            }
            if (!dup) {
                put(&seen, e.text.as_str());
                if (out.len() > 0) {
                    out.push('\n');
                }
                out.append(e.text.as_str());
            }
        }
    }
    return out;
}

// volt/expand: what the comptime code in a document (or on params.line, 0-based) became, as
// [{ range, text }] in the order it was checked
attach fn expand(this: lsp_server&, params: std::json::value&) -> std::json::value {
    var out = std::json::array();
    val doc = this.checked_doc(params) ?? return out;
    val c = &*doc.chk;
    var places = this.places(c.files);
    val line = params.get("line").as_num();
    for (e&) in c.expansions.items() {
        if (e.at.file != doc.file) {
            continue;
        }
        var r = places.range(e.at) ?? continue;
        if (line == null || (r.get("start").get("line").as_num() ?? 0.0) == (line ?? 0.0)) {
            var o = std::json::object();
            o.set("range", move r);
            o.set("text", std::json::string(e.text.as_str()));
            out.add(move o);
        }
    }
    return out;
}

attach fn definition(this: lsp_server&, params: std::json::value&) -> std::json::value {
    val s = this.spot(params) ?? return std::json::value::NULL;
    val def = def_at(s.c, s.doc.file, s.at) ?? return std::json::value::NULL;
    var places = this.places(s.c.files);
    return places.location(def) ?? std::json::value::NULL;
}

attach fn references(this: lsp_server&, params: std::json::value&) -> std::json::value {
    var out = std::json::array();
    val s = this.spot(params) ?? return out;
    val def = def_at(s.c, s.doc.file, s.at) ?? return out;
    var spans: std::vec<span> = {};
    if ((params.get("context").get("includeDeclaration").as_bool() ?? false) && is_name(s.c, def)) {
        put(&spans, def);
    }
    for (u&) in uses_of(s.c, def).items() {
        put(&spans, *u);
    }
    var places = this.places(s.c.files);
    for (x&) in spans.items() {
        var l = places.location(*x) ?? continue;
        out.add(move l);
    }
    return out;
}

// the document's declarations: of its current text, those that parse
attach fn symbols(this: lsp_server&, params: std::json::value&) -> std::json::value {
    var out = std::json::array();
    val doc = this.find_doc(params) ?? return out;
    val t = lex_typed(doc.text.as_str());
    var names: std::map<str, bool> = {};
    collect_generic_names(&t.toks, &names);
    var p: parser = { src: t.text.as_str(), toks: &t.toks, pos: 0, generics: &names };
    val items = p.items(false);
    val lines = lines_of(doc.text.as_str());
    add_symbols(&lines, &items, &out);
    return out;
}

fn add_symbols(lines: lsp_text&, items: std::vec<item>&, out: std::json::value&) -> void {
    for (it&) in items.items() {
        var name = "";
        var kind = 0.0;
        var kids = std::json::array();
        match (it.kind) {
            .FN(f&) => {
                name = f.name;
                kind = 12.0;
                if (f.is_attach) {
                    kind = 6.0;
                }
            },
            .STRUCT(s&) => {
                name = s.name;
                kind = 23.0;
                for (f&) in s.fields.items() {
                    kids.add(symbol(lines, f.name, 8.0, f.span, std::json::array()));
                }
            },
            .ENUM(e&) => {
                name = e.name;
                kind = 10.0;
                for (v&) in e.variants.items() {
                    kids.add(symbol(lines, v.name, 22.0, v.span, std::json::array()));
                }
            },
            .TRAIT(n, fs&) => {
                name = n;
                kind = 11.0;
                add_symbols(lines, fs, &kids);
            },
            .ATTACH(a, b, fs&) => { add_symbols(lines, fs, out); },
            .ALIAS(n, t) => {
                name = n;
                kind = 26.0; // TypeParameter: LSP has no alias kind (rust-analyzer uses this one too)
            },
            .NAMESPACE(path&, xs&) => {
                if (path.len > 0) {
                    name = *path.at(path.len - 1);
                }
                kind = 3.0;
                add_symbols(lines, xs, &kids);
            },
            .GLOBAL(l&) => {
                match (l.pat.kind) {
                    .BIND(n) => {
                        name = n;
                        kind = 13.0;
                    },
                    default => {},
                }
            },
            default => {},
        }
        if (name.len > 0) {
            out.add(symbol(lines, name, kind, it.span, move kids));
        }
    }
}

// a DocumentSymbol: its whole span, and where its name is
fn symbol(lines: lsp_text&, name: str, kind: f64, s: span, kids: std::json::value) -> std::json::value {
    var o = std::json::object();
    o.set("name", std::json::string(name));
    o.set("kind", std::json::number(kind));
    o.set("range", lines.range(s));
    o.set("selectionRange", lines.range(find_word(lines.text, s, name, false) ?? s));
    o.set("children", move kids);
    return o;
}
