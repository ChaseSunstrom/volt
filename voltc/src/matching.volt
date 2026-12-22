// match: an if-chain, each arm jumps to the end label. A binding copies its payload when the arm
// starts; a `x&` binding is a T& to the payload in place. Exhaustive = an unguarded catch-all, or
// unguarded arms that together match every value (covers_all). A port of bootstrap/check/matching.rs,
// which knows only whole variants and bools.
use std::mem;

// what the unguarded arms so far cover, for check_exhaustive
struct coverage {
    all: bool = false;
    variants: idset = {};
    has_false: bool = false;
    has_true: bool = false;
    lens: std::vec<usize> = {}; // slice lengths covered exactly
    open: usize? = null;        // every slice length from this one up (a [.., x] arm)
}

// a local an arm declares, initialized from c (the payload's place, or its address for x&)
struct pat_bind {
    name: str;
    ty: u32;
    c: u32;
    by_ref: bool = false; // an x& binding, pointing into the matched place
}

// a pattern compiled against the scrutinee's place: its test, the locals it binds, and what an unguarded
// arm with it covers (irrefutable = matches every value)
struct pat_out {
    test: u32?;  // none: always matches
    binds: std::vec<pat_bind> = {};
    irrefutable: bool;
    variant: usize? = null;
    // a pattern matching a whole variant: the tag it tests and the value, so a match can switch on it
    case_tag: u32? = null;
    case_value: i128 = 0;
    bool_val: bool? = null;
    // a slice pattern whose elements all match anything: the lengths it covers, lens_n exactly or
    // (lens_open, with a `..`) lens_n and more
    lens_n: usize? = null;
    lens_open: bool = false;
}

// `match (scrut) { arms }`: an if-chain over the scrutinee's slot. Its type is want, else the first arm
// with a value; NEVER when every arm leaves
attach fn match_expr(this: checker&, scrut: expr&, arms: std::vec<arm>&, want: u32?, span: span) -> compile_error!tval {
    var s = try this.expr(scrut, null);
    // a reference is matched as what it refers to, in place: match (r) is match (*r)
    match (*this.t.get(s.ty)) {
        .REF(t) => {
            var r = vnew(t, this.ir.deref(s.c, t));
            r.lv = true;
            r.mutable = true;
            r.pure = s.pure;
            through(&r, s);
            s = r;
        },
        default => {},
    }
    if (s.ty == VOID || s.ty == NEVER || s.ty == NULL_TY) {
        return fails(scrut.span, "can't match on this; it has no value");
    }
    // what x& bindings reach: the matched place, as &place would (lends.volt)
    var mp = vnew(0, 0);
    addr_prov(&mp, &s);
    mp.own = s.own; // x& bindings change it
    // a slice's elements are what it points at, as s[i] reaches them
    match (*this.t.get(s.ty)) {
        .SLICE(x) => {
            mp.ro = s.ro;
            mp.via = s.via;
        },
        default => {},
    }
    var outp = vnew(0, 0); // the arms' values: read-only where any is
    val st = s.ty;
    // a place is matched where it is (x& bindings point into it; plain ones copy the payload when the
    // arm starts). A temporary gets a slot of its own, read again by the cleanup after the arms
    var m: u32 = 0;
    var place: u32 = 0;
    var stmts: std::vec<u32> = {};
    if (s.lv) {
        val rt = this.t.ref_to(st);
        m = this.slot("_mp", rt);
        place = this.ir.deref(m, st);
        put(&stmts, this.decl_at(m, this.ir.addr(s.c, rt)));
    } else {
        m = this.slot("_m", st);
        place = m;
        put(&stmts, this.decl_at(m, s.c));
    }
    val end = this.ir.label();
    var r: local_ref? = null;
    var result_ty: u32? = null;
    if ((want ?? VOID) != VOID) {
        result_ty = want;
    }
    var cov: coverage = {};
    var all_never = true;
    // a temporary scrutinee that owns something is deleted after the match, and by any return,
    // break or continue out of an arm (an exit of the scope around the arms)
    val tmp_drop = !s.lv && (try this.needs_drop(st));
    var around: scope = {};
    if (tmp_drop) {
        val flag = this.flag_for(m);
        put(&stmts, this.decl_at(flag, this.ir.boolean(true)));
        put(&around.exits, exit::DROP(m, try this.drop_fn(st), flag));
    }
    put(&this.cx.scopes, move around);
    // moves are tracked per arm, as per branch of an if: each arm starts from the moves before the
    // match (plus earlier guards': a guard runs even when its arm isn't taken), and the code after
    // sees the moves of the arms that reach it
    var base = copy this.cx.moved;
    var after = copy base;
    var codes: std::vec<arm_code> = {};
    for (a&) in arms.items() {
        this.cx.moved = copy base;
        put(&this.cx.scopes, {});
        val res = this.match_arm(a, place, st, &result_ty, &r, &cov, &all_never, end, &base, &after, &mp, &outp);
        this.cx.scopes.pop();
        val arm_c = res catch |e| {
            this.cx.scopes.pop();
            return copy e;
        };
        put(&codes, arm_c);
    }
    this.cx.scopes.pop();
    after.add_all(&base);
    this.cx.moved = move after;
    try this.check_exhaustive(st, &cov, arms, span);
    // the arms cover every value, so falling off them means a corrupt value (say, a bad tag from C)
    var none_matched = this.ir.panic("no match arm matched", this.loc(span));
    if (this.opts.release) {
        none_matched = this.ir.node(ir_kind::UNREACHABLE, NEVER);
    }
    // whole variants and a last catch-all: a switch on the tag, with an unreachable default when
    // nothing catches all (an interpreter's match in a loop then gets a jump table LLVM can copy into
    // each arm, instead of one shared dispatch); else the if-chain
    var sw: u32? = null;
    if (codes.len >= 2) {
        sw = this.match_switch(&codes, none_matched);
    }
    if (sw) {
        put(&stmts, sw);
    } else {
        for (c&) in codes.items() {
            put(&stmts, c.code);
        }
        put(&stmts, none_matched);
    }
    put(&stmts, this.ir.label_at(end));
    if (tmp_drop) {
        val d = try this.drop_fn(st);
        put(&stmts, this.call_fn(d, nodes(this.ir.addr(m, this.t.ref_to(st))), VOID));
    }
    if (result_ty != null && !all_never) {
        val t = result_ty ?? 0;
        val rl = r ?? this.tmp_local("mr", t);
        var out = vnew(t, this.ir.seq(move stmts, rl.c, t));
        merge_prov(&out, &outp);
        return out;
    }
    var t = VOID;
    if (all_never && arms.len > 0) {
        t = NEVER;
    }
    return vnew(t, this.ir.seq(move stmts, null, t));
}

// one arm's code: the whole arm, `if (test) { binds; [if (guard)] { body; goto end; } }`, and its
// parts for a switch: what's inside the if, and the tag and value that decide it (none when the test
// is anything else, or there's a guard)
struct arm_code {
    code: u32;
    inner: u32;
    case_tag: u32?;
    case_value: i128;
    irrefutable: bool;
}

// one arm (see arm_code). Updates the shared result type and slot, coverage and move sets
attach fn match_arm(this: checker&, a: arm&, m: u32, st: u32, result_ty: u32?&, r: local_ref?&, cov: coverage&, all_never: bool&, end: u32, base: idset&, after: idset&, mp: tval&, outp: tval&) -> compile_error!arm_code {
    val p = try this.pat_code(&a.pat, m, st);
    var body_stmts: std::vec<u32> = {};
    this.lsp_at = a.pat.span;
    for (b&) in p.binds.items() {
        val local = this.new_local(b.name, b.ty, false);
        if (b.by_ref) {
            this.note_mut(mp);
            val x = this.scope_top().vars.get(b.name);
            if (x) {
                x.ro = mp.ro;
                x.via = mp.via;
                x.root = mp.root;
            }
        }
        put(&body_stmts, this.decl_at(local, b.c));
    }
    var guard: u32? = null;
    if (a.guard) {
        guard = (try this.expr_as(&a.guard, BOOL)).c;
    }
    *base = copy this.cx.moved;
    val body = try this.expr(&a.body, *result_ty);
    val reaches = body.ty != NEVER;
    var body_code: std::vec<u32> = {};
    if (body.ty == NEVER) {
        put(&body_code, body.c);
    } else {
        *all_never = false;
        if (body.ty == VOID) {
            if (*result_ty != null) {
                return fails(a.body.span, "this arm has no value, but the others do");
            }
            put(&body_code, body.c);
        } else {
            if (*result_ty == null) {
                *result_ty = body.ty;
            }
            val t = (*result_ty).value;
            // the arm's value is the match's: an owned local moves out, a payload it only borrows can't
            val b = try this.take_into(body, t, a.body.span);
            merge_prov(outp, &b);
            if ((*r).none) {
                *r = this.tmp_local("mr", t);
            }
            put(&body_code, this.ir.assign((*r).value.c, b.c));
        }
        put(&body_code, this.ir.goto_(end));
    }
    if (reaches) {
        after.add_all(&this.cx.moved);
    }
    if (a.guard == null) {
        if (p.irrefutable) {
            cov.all = true;
        }
        if (p.variant) {
            cov.variants.add(@cast<u32>(p.variant));
        }
        // inside `if (p.bool_val)` the optional is narrowed, so the inner test reads the bool itself
        if (p.bool_val) {
            if (p.bool_val) {
                cov.has_true = true;
            } else {
                cov.has_false = true;
            }
        }
        val ln = p.lens_n;
        if (ln) {
            if (p.lens_open) {
                val co = cov.open;
                if (co == null || ln < (co ?? 0)) {
                    cov.open = ln;
                }
            } else {
                put(&cov.lens, ln);
            }
        }
    }
    if (guard) {
        put(&body_stmts, this.ir.if_(guard, this.ir.block(move body_code), null));
    } else {
        for (x&) in body_code.items() {
            put(&body_stmts, *x);
        }
    }
    val inner = this.ir.block(move body_stmts);
    var case_tag: u32? = null;
    if (a.guard == null) {
        case_tag = p.case_tag;
    }
    val irrefutable = a.guard == null && p.test == null;
    if (p.test) {
        return { code: this.ir.if_(p.test, inner, null), inner: inner, case_tag: case_tag, case_value: p.case_value, irrefutable: irrefutable };
    }
    return { code: inner, inner: inner, case_tag: case_tag, case_value: p.case_value, irrefutable: irrefutable };
}

// the arms as a switch on their tag (see match_expr), or none when an arm is guarded or tests anything
// but the tag. A catch-all arm is the default (the arms after it never run); an arm whose variant an
// earlier one took never runs either
attach fn match_switch(this: checker&, codes: std::vec<arm_code>&, none_matched: u32) -> u32? {
    var tag: u32? = null;
    var cases: std::vec<case_arm> = {};
    var dflt = none_matched;
    for (c&) in codes.items() {
        if (c.irrefutable) {
            dflt = c.inner;
            break;
        }
        val t = c.case_tag ?? return null;
        if (tag == null) {
            tag = t;
        }
        var seen = false;
        for (x&) in cases.items() {
            if (x.value == c.case_value) {
                seen = true;
            }
        }
        if (!seen) {
            put(&cases, { value: c.case_value, body: c.inner });
        }
    }
    val on = tag ?? return null;
    return this.ir.node(ir_kind::SWITCH(on, move cases, dflt), VOID);
}

// an error unless the unguarded arms match every value of type t: one that matches anything, every
// variant, member or length whole, or parts that add up (covers_all)
attach fn check_exhaustive(this: checker&, t: u32, cov: coverage&, arms: std::vec<arm>&, span: span) -> compile_error!void {
    if (cov.all) {
        return;
    }
    val e = this.whole_coverage(t, cov, span) ?? return;
    var rows: std::vec<std::vec<pat*>> = {};
    for (a&) in arms.items() {
        if (a.guard == null) {
            var row: std::vec<pat*> = {};
            put(&row, &a.pat);
            put(&rows, move row);
        }
    }
    var fuel: usize = 20000;
    if (this.covers_all(&rows, nodes(t), &fuel)) {
        return;
    }
    return copy e;
}

// the error when the arms matching a whole variant, member, bool or slice length don't cover t
attach fn whole_coverage(this: checker&, t: u32, cov: coverage&, span: span) -> compile_error? {
    this.whole_covered(t, cov, span) catch |e| { return copy e; };
    return null;
}

attach fn whole_covered(this: checker&, t: u32, cov: coverage&, span: span) -> compile_error!void {
    // slices and str: every length; an array: its one length
    var seq = false;
    var arr_len: u64? = null;
    match (*this.t.get(t)) {
        .SLICE(x) => { seq = true; },
        .STR => { seq = true; },
        .ARRAY(x, n) => { arr_len = n; },
        default => {},
    }
    if (seq) {
        var upto: usize = 0;
        val co = cov.open;
        if (co) {
            upto = co;
        } else if (cov.lens.len == 0) {
            return fail(span, fmt("match on {} needs a default arm", this.ty_name(t))); // ("a", "b": no length whole)
        } else {
            for (x&) in cov.lens.items() {
                if (*x + 1 > upto) {
                    upto = *x + 1;
                }
            }
        }
        var n: usize = 0;
        while (n <= upto) {
            if (!covers_len(cov, n)) {
                return fail(span, fmt("match doesn't handle a slice of length {} (add arms or a default)", unum(@cast<u64>(n))));
            }
            n += 1;
        }
        return;
    }
    val al = arr_len;
    if (al) {
        if (covers_len(cov, @cast<usize>(al))) {
            return;
        }
    }
    val eid = this.enum_of(t);
    if (eid) {
        var missing: std::string = {};
        val names = &this.ei(eid).names;
        for (i) in 0..names.len {
            if (!cov.variants.has(@cast<u32>(i))) {
                if (missing.len() > 0) {
                    missing.append(", ");
                }
                missing.append(*names.at(i));
            }
        }
        if (missing.len() == 0) {
            return;
        }
        return fail(span, fmt("match doesn't handle {} (add arms or a default)", move missing));
    }
    match (*this.t.get(t)) {
        .TRAIT_UNION(u) => {
            val members = copy this.ui(u).members;
            var missing: std::string = {};
            for (i) in 0..members.len {
                if (!cov.variants.has(@cast<u32>(i))) {
                    if (missing.len() > 0) {
                        missing.append(", ");
                    }
                    missing.append(this.ty_name(*members.at(i)).as_str());
                }
            }
            if (missing.len() == 0) {
                return;
            }
            return fail(span, fmt("match doesn't handle {} (add arms or a default)", move missing));
        },
        default => {},
    }
    if (t == BOOL && cov.has_false && cov.has_true) {
        return;
    }
    if (this.t.opt_inner(t) != null) {
        return fail(span, fmt("match on {} needs arms for null and every value, or a default", this.ty_name(t)));
    }
    return fail(span, fmt("match on {} needs a default arm", this.ty_name(t)));
}

// whether the unguarded arms so far cover slices of length n
fn covers_len(cov: coverage&, n: usize) -> bool {
    for (x&) in cov.lens.items() {
        if (*x == n) {
            return true;
        }
    }
    val co = cov.open;
    if (co) {
        return n >= co;
    }
    return false;
}

// ---------- arms that add up ----------

// one kind of value the first of a row's patterns is asked about, for covers_all
enum pat_case {
    ANY,            // a value no pattern names: only a catch-all matches
    VARIANT: usize, // this variant (or trait union member)
    INT: i128,      // this integer, or a bool as 0 or 1
    NONE,           // null
    SOME,           // an optional's value
    TUPLE,
    LEN: usize,     // a slice, str or array this long
}

// Do these rows, one per unguarded arm, match every combination of values of types tys? A row has a
// pattern for each value (null: anything). The first type is split into the cases the patterns tell
// apart, each going on with the rows that match it and the values it holds: a variant's payload, a
// tuple's elements. fuel bounds the work; out of it the answer is no, and the match wants a default
attach fn covers_all(this: checker&, rows: std::vec<std::vec<pat*>>&, tys: std::vec<u32>, fuel: usize&) -> bool {
    if (rows.len == 0 || *fuel == 0) {
        return false;
    }
    *fuel -= 1;
    if (tys.len == 0) {
        return true;
    }
    val t = *tys.at(0);
    val kind = copy *this.t.get(t);
    match (kind) {
        .BOOL => {
            return this.covers_case(rows, &tys, pat_case::INT(0), {}, fuel) && this.covers_case(rows, &tys, pat_case::INT(1), {}, fuel);
        },
        .INT(k) => {
            if (!k.signed() && k.bits() == 128) {
                return this.covers_case(rows, &tys, pat_case::ANY, {}, fuel); // (its maximum is past an i128)
            }
            // from the smallest value and from each place a pattern starts or has just ended, every
            // value up to the next such place is matched by the same arms
            var starts: std::vec<i128> = {};
            put(&starts, int_low(k));
            for (r&) in rows.items() {
                val iv = this.pat_ints(*r.at(0)) ?? continue;
                put(&starts, iv.0);
                if (iv.1 < int_high(k)) {
                    put(&starts, iv.1 + 1);
                }
            }
            for (v&) in starts.items() {
                if (!this.covers_case(rows, &tys, pat_case::INT(*v), {}, fuel)) {
                    return false;
                }
            }
            return true;
        },
        .OPT(x) => {
            return this.covers_case(rows, &tys, pat_case::NONE, {}, fuel) && this.covers_case(rows, &tys, pat_case::SOME, nodes(x), fuel);
        },
        .TUPLE(ts&, names) => { return this.covers_case(rows, &tys, pat_case::TUPLE, copy *ts, fuel); },
        .ENUM(e) => {
            for (i) in 0..this.ei(e).names.len {
                val ps = this.enum_payloads(e, {}) catch |x| { return false; };
                var holds: std::vec<u32> = {};
                val pt = *ps.at(i);
                if (pt) {
                    match (*this.t.get(pt)) {
                        .TUPLE(ts&, names) => { holds = copy *ts; },
                        default => { put(&holds, pt); },
                    }
                }
                if (!this.covers_case(rows, &tys, pat_case::VARIANT(i), move holds, fuel)) {
                    return false;
                }
            }
            return true;
        },
        .TRAIT_UNION(u) => {
            for (i) in 0..this.ui(u).members.len {
                if (!this.covers_case(rows, &tys, pat_case::VARIANT(i), nodes(*this.ui(u).members.at(i)), fuel)) {
                    return false;
                }
            }
            return true;
        },
        .SLICE(x) => { return this.covers_lens(rows, &tys, x, fuel); },
        .STR => { return this.covers_lens(rows, &tys, U8, fuel); },
        .ARRAY(x, n) => {
            if (n <= 64) {
                val len = @cast<usize>(n);
                return this.covers_case(rows, &tys, pat_case::LEN(len), times(x, len), fuel);
            }
        },
        default => {},
    }
    return this.covers_case(rows, &tys, pat_case::ANY, {}, fuel);
}

// covers_all for a slice of elements x: every length up to one more than the longest pattern's, which
// stands for all the longer ones (a `..` takes the rest of those)
attach fn covers_lens(this: checker&, rows: std::vec<std::vec<pat*>>&, tys: std::vec<u32>&, x: u32, fuel: usize&) -> bool {
    var most: usize = 0;
    for (r&) in rows.items() {
        val p = *r.at(0) ?? continue;
        match (p.kind) {
            .SLICE(ps&, rest) => {
                if (ps.len > most) {
                    most = ps.len;
                }
            },
            default => {},
        }
    }
    for (n) in 0..=(most + 1) {
        if (!this.covers_case(rows, tys, pat_case::LEN(n), times(x, n), fuel)) {
            return false;
        }
    }
    return true;
}

// covers_all for the values that are case c in their first place, which hold values of types holds
attach fn covers_case(this: checker&, rows: std::vec<std::vec<pat*>>&, tys: std::vec<u32>&, c: pat_case, holds: std::vec<u32>, fuel: usize&) -> bool {
    var next: std::vec<std::vec<pat*>> = {};
    for (r&) in rows.items() {
        var row = this.case_cells(*r.at(0), *tys.at(0), c, holds.len) ?? continue;
        for (i) in 1..r.len {
            put(&row, *r.at(i));
        }
        put(&next, move row);
    }
    var rest = move holds;
    for (i) in 1..tys.len {
        put(&rest, *tys.at(i));
    }
    return this.covers_all(&next, move rest, fuel);
}

// the patterns p has for the n values a case c of type t holds; none when p doesn't match that case
attach fn case_cells(this: checker&, p: pat*, t: u32, c: pat_case, n: usize) -> std::vec<pat*>? {
    var out: std::vec<pat*> = {};
    val q = p ?? return anything(n);
    val held = this.t.opt_inner(t);
    if (held) {
        if (this.in_value(q, held)) {
            match (c) {
                .SOME => {
                    put(&out, q);
                    return out;
                },
                default => { return null; },
            }
        }
    }
    match (q.kind) {
        .WILD => { return anything(n); },
        .BIND_REF(name) => { return anything(n); },
        .BIND(name) => {
            // a bare name that's a variant's matches that variant (pat_code)
            val i = this.variant_index(this.enum_of(t) ?? return anything(n), name) ?? return anything(n);
            match (c) {
                .VARIANT(x) => {
                    if (x == i) {
                        return anything(n);
                    }
                },
                default => {},
            }
            return null;
        },
        .LIT(e&) => {
            match (c) {
                .NONE => {
                    if (is_null_lit(e)) {
                        return out;
                    }
                },
                default => {},
            }
        },
        .TUPLE(ps&) => {
            match (c) {
                .TUPLE => { return cells(ps); },
                default => {},
            }
        },
        .SLICE(ps&, rest) => {
            match (c) {
                .LEN(len) => {
                    var at = ps.len;
                    var open = false;
                    if (rest) {
                        at = rest.at;
                        open = true;
                    }
                    if (ps.len > len || (!open && ps.len != len)) {
                        return null;
                    }
                    // what's before the .. first, what's after it last, and anything between
                    for (i) in 0..at {
                        put(&out, ps.at(i));
                    }
                    for (i) in ps.len..len {
                        put(&out, null);
                    }
                    for (i) in at..ps.len {
                        put(&out, ps.at(i));
                    }
                    return out;
                },
                default => {},
            }
        },
        .CTOR(path&, args&) => {
            match (c) {
                .VARIANT(x) => {
                    if ((this.ctor_index(path, t) ?? return null) != x) {
                        return null;
                    }
                    val ps = ptr_of(args) ?? return anything(n);
                    if (ps.len == n) {
                        return cells(ps);
                    }
                    if (ps.len == 0) {
                        return anything(n);
                    }
                    // one pattern for a payload of several: a tuple pattern, or a name for it all
                    match (ps.at(0).kind) {
                        .TUPLE(xs&) => { return cells(xs); },
                        .WILD => { return anything(n); },
                        .BIND(name) => { return anything(n); },
                        .BIND_REF(name) => { return anything(n); },
                        default => {},
                    }
                },
                default => {},
            }
        },
        default => {},
    }
    // a number, a bool or a range
    match (c) {
        .INT(v) => {
            val iv = this.pat_ints(q) ?? return null;
            if (iv.0 <= v && v <= iv.1) {
                return out;
            }
        },
        default => {},
    }
    return null;
}

// which variant of enum t, or member of trait union t, a pattern's path names
attach fn ctor_index(this: checker&, path: ctor_path&, t: u32) -> usize? {
    match (*path) {
        .DOT(n) => { return this.variant_index(this.enum_of(t) ?? return null, n); },
        .PATH(p&) => {
            val eid = this.enum_of(t);
            if (eid) {
                return this.variant_index(eid, p.last());
            }
            val m = this.resolve_type_path(p, this.cx.env) catch |e| { return null; };
            return this.union_member(t, m);
        },
    }
}

// the integers a literal or range pattern matches, first and last (a bool is 0 or 1); none for any
// other pattern, an empty range, and bounds that aren't known here
attach fn pat_ints(this: checker&, p: pat*) -> (i128, i128)? {
    val q = p ?? return null;
    match (q.kind) {
        .LIT(e&) => {
            val v = this.pat_int(e) ?? return null;
            return (v, v);
        },
        .RANGE(lo&, hi&, incl) => {
            val l = this.pat_int(lo) ?? return null;
            var h = this.pat_int(hi) ?? return null;
            if (!incl) {
                if (h <= l) {
                    return null;
                }
                h -= 1;
            }
            if (h < l) {
                return null;
            }
            return (l, h);
        },
        default => { return null; },
    }
}

// a pattern's literal, or a global constant it names, as an integer
attach fn pat_int(this: checker&, e: expr&) -> i128? {
    match (e.kind) {
        .BOOL(b) => {
            if (b) {
                return 1;
            }
            return 0;
        },
        .INT(v) => {
            if (v > 170141183460469231731687303715884105727) {
                return null;
            }
            return @cast<i128>(v);
        },
        .PATH(p&) => {
            if (p.is_single() && this.lookup_local(p.segs.at(0).name) != null) {
                return null;
            }
        },
        .CHAR(c) => {},
        .UNARY(op, x) => {},
        default => { return null; },
    }
    return this.const_int_simple(e, this.cx.env) catch |x| { return null; };
}

// n patterns that match anything
fn anything(n: usize) -> std::vec<pat*> {
    var out: std::vec<pat*> = {};
    for (i) in 0..n {
        put(&out, null);
    }
    return out;
}

fn cells(ps: std::vec<pat>&) -> std::vec<pat*> {
    var out: std::vec<pat*> = {};
    for (p&) in ps.items() {
        put(&out, p);
    }
    return out;
}

// n times type t
fn times(t: u32, n: usize) -> std::vec<u32> {
    var out: std::vec<u32> = {};
    for (i) in 0..n {
        put(&out, t);
    }
    return out;
}

// the smallest and largest value of an integer type (u128's largest is past an i128)
fn int_low(k: int_ty) -> i128 {
    if (!k.signed()) {
        return 0;
    }
    return int_min(k);
}

fn int_high(k: int_ty) -> i128 {
    if (k.signed()) {
        return -1 - int_min(k);
    }
    return ((@cast<i128>(1) << (k.bits() - 1)) - 1) * 2 + 1;
}

// a pattern that always matches and binds nothing
fn any_pat() -> pat_out {
    return { test: null, irrefutable: true };
}

// both tests hold (either may be "always")
attach fn and_test(this: checker&, a: u32?, b: u32?) -> u32? {
    if (a == null) {
        return b;
    }
    if (b == null) {
        return a;
    }
    return this.ir.binary(binop_ir::AND, a ?? 0, b ?? 0, BOOL);
}

// against an optional of x, does pattern p match the value in it? null matches none, and `_` and a name
// the whole optional (but a name that's one of x's variants is that variant, as in pat_code)
attach fn in_value(this: checker&, p: pat&, x: u32) -> bool {
    match (p.kind) {
        .WILD => { return false; },
        .BIND_REF(n) => { return false; },
        .BIND(n) => { return this.variant_index(this.enum_of(x) ?? return false, n) != null; },
        .LIT(e&) => { return !is_null_lit(e); },
        default => { return true; },
    }
}

// compiles pattern p against the place c of type t
attach fn pat_code(this: checker&, p: pat&, c: u32, t: u32) -> compile_error!pat_out {
    val span = p.span;
    val held = this.t.opt_inner(t);
    if (held) {
        if (this.in_value(p, held)) {
            // there's a value, and p matches it (tested in that order)
            val parts = this.opt_parts(t, c);
            val o = try this.pat_code(p, parts.value, held);
            return { test: this.and_test(parts.has, o.test), binds: copy o.binds, irrefutable: false };
        }
    }
    match (p.kind) {
        .WILD => { return any_pat(); },
        .BIND_REF(n) => {
            val rt = this.t.ref_to(t);
            var o = any_pat();
            put(&o.binds, { name: n, ty: rt, c: this.ir.addr(c, rt), by_ref: true });
            return o;
        },
        .BIND(n) => {
            val eid = this.enum_of(t);
            // a bare name that is one of the enum's variants matches that variant instead of binding
            if (eid != null && this.variant_index(eid ?? 0, n) != null) {
                val q: pat = { kind: pat_kind::CTOR(ctor_path::DOT(n), null), span: span };
                return this.pat_code(&q, c, t);
            }
            var o = any_pat();
            put(&o.binds, { name: n, ty: t, c: c });
            return o;
        },
        .LIT(e&) => {
            // null stays null (compare tests any optional against it); other literals take the
            // matched value's type
            var want: u32? = t;
            match (e.kind) {
                .NULL => { want = null; },
                default => {},
            }
            val v = try this.expr(e, want);
            var bool_val: bool? = null;
            if (t == BOOL) {
                match (e.kind) {
                    .BOOL(b) => { bool_val = b; },
                    default => {},
                }
            }
            val test = try this.compare(binop::EQ, vpure(t, c), v, span);
            return { test: test.c, irrefutable: false, bool_val: bool_val };
        },
        .RANGE(lo&, hi&, incl) => {
            if (this.t.int_of(t) == null) {
                return fail(span, fmt("range patterns need an integer, found {}", this.ty_name(t)));
            }
            val l = try this.expr_as(lo, t);
            val h = try this.expr_as(hi, t);
            var op = binop_ir::LT;
            if (incl) {
                op = binop_ir::LE;
            }
            val test = this.ir.binary(binop_ir::AND, this.ir.binary(binop_ir::GE, c, l.c, BOOL), this.ir.binary(op, c, h.c, BOOL), BOOL);
            return { test: test, irrefutable: false };
        },
        .TUPLE(pats&) => {
            var ts: std::vec<u32> = {};
            match (*this.t.get(t)) {
                .TUPLE(xs, names) => { ts = copy xs; },
                default => { return fail(span, fmt("tuple pattern, but the value is a {}", this.ty_name(t))); },
            }
            if (ts.len != pats.len) {
                return fail(span, fmt2("expected {} elements, found {}", unum(@cast<u64>(ts.len)), unum(@cast<u64>(pats.len))));
            }
            return this.sub_pats(pats, &ts, c);
        },
        .SLICE(pats&, rest) => {
            // a slice's or str's elements through its pointer, an array's in place
            var elem: u32 = 0;
            var len: u32 = 0;
            var base: u32 = c;
            var is_array = false;
            match (*this.t.get(t)) {
                .SLICE(x) => {
                    elem = x;
                    len = this.ir.field(c, 1, USIZE);
                    base = this.ir.field(c, 0, this.t.intern(tyk::PTR(x)));
                },
                .STR => {
                    elem = U8;
                    len = this.ir.field(c, 1, USIZE);
                    base = this.ir.field(c, 0, this.t.intern(tyk::PTR(U8)));
                },
                .ARRAY(x, n) => {
                    elem = x;
                    len = this.ir.int(@cast<i128>(n), USIZE);
                    is_array = true;
                },
                default => { return fail(span, fmt("slice pattern, but the value is a {}", this.ty_name(t))); },
            }
            val n = pats.len;
            var split = n;
            val rr = rest;
            if (rr) {
                split = rr.at;
            }
            // elements before the .. count from the front, the ones after it from the back
            var out = any_pat();
            for (i) in 0..n {
                var idx = this.ir.int(@cast<i128>(i), USIZE);
                if (i >= split) {
                    idx = this.ir.binary(binop_ir::SUB, len, this.ir.int(@cast<i128>(n - i), USIZE), USIZE);
                }
                val o = try this.pat_code(pats.at(i), this.ir.index(base, idx, elem), elem);
                out.test = this.and_test(out.test, o.test);
                for (b&) in o.binds.items() {
                    put(&out.binds, *b);
                }
                out.irrefutable = out.irrefutable && o.irrefutable;
            }
            var op = binop_ir::EQ;
            if (rr) {
                op = binop_ir::GE;
            }
            // the length first: the elements are only read when it holds
            out.test = this.and_test(this.ir.binary(op, len, this.ir.int(@cast<i128>(n), USIZE), BOOL), out.test);
            if (rr) {
                val nm = rr.name;
                if (nm) {
                    var st = this.t.intern(tyk::SLICE(elem));
                    if (t == STR) {
                        st = STR;
                    }
                    val pt = this.t.intern(tyk::PTR(elem));
                    var p0 = base;
                    if (is_array) {
                        p0 = this.ir.addr(this.ir.index(c, this.ir.int(0, USIZE), elem), pt);
                    }
                    var inits: std::vec<field_init> = {};
                    put(&inits, { field: 0, value: this.ir.binary(binop_ir::ADD, p0, this.ir.int(@cast<i128>(rr.at), USIZE), pt) });
                    put(&inits, { field: 1, value: this.ir.binary(binop_ir::SUB, len, this.ir.int(@cast<i128>(n), USIZE), USIZE) });
                    put(&out.binds, { name: nm, ty: st, c: this.ir.node(ir_kind::AGG(move inits), st) });
                }
            }
            if (out.irrefutable) {
                out.lens_n = n;
                out.lens_open = rr != null;
            }
            out.irrefutable = false;
            return out;
        },
        .CTOR(path&, args&) => {
            match (*this.t.get(t)) {
                .TRAIT_UNION(u) => {
                    match (*path) {
                        .PATH(pp&) => { return this.union_pat(pp, ptr_of(args), c, t, span); },
                        default => {},
                    }
                },
                default => {},
            }
            return this.ctor_pat(path, ptr_of(args), c, t, span);
        },
    }
}

// member-type pattern on a trait union: circle(c)
attach fn union_pat(this: checker&, pp: path&, args: std::vec<pat>*, c: u32, t: u32, span: span) -> compile_error!pat_out {
    val mty = try this.resolve_type_path(pp, this.cx.env);
    val i = this.union_member(t, mty) ?? return fail(span, fmt2("{} isn't one of the types in {}", this.ty_name(mty), this.ty_name(t)));
    val tag = this.ir.field(c, 0, int_id(int_ty::U16));
    val test = this.ir.binary(binop_ir::EQ, tag, this.ir.int(@cast<i128>(i), int_id(int_ty::U16)), BOOL);
    val mc = this.ir.field(c, @cast<u32>(i) + 1, mty);
    if (args == null || (args ?? return fails(span, "")).len == 0) {
        return { test: test, irrefutable: false, variant: i, case_tag: tag, case_value: @cast<i128>(i) };
    }
    val a = args ?? return fails(span, "");
    if (a.len != 1) {
        return fails(span, "a type pattern takes one name: circle(c)");
    }
    var o = try this.pat_code(a.at(0), mc, mty);
    val full = o.irrefutable;
    o.test = this.and_test(test, o.test);
    o.irrefutable = false;
    o.variant = null;
    if (full) {
        o.variant = i;
        o.case_tag = tag;
        o.case_value = @cast<i128>(i);
    }
    o.bool_val = null;
    return o;
}

// a variant pattern: `.X(sub)`, `X(sub)` or `Enum::X(sub)`, with an optional payload pattern
attach fn ctor_pat(this: checker&, path: ctor_path&, args: std::vec<pat>*, c: u32, t: u32, span: span) -> compile_error!pat_out {
    // which enum + variant
    var ety = t;
    var name: str = "";
    match (*path) {
        .DOT(n) => { name = n; },
        .PATH(p&) => {
            if (p.segs.len == 1) {
                name = p.segs.at(0).name;
            } else {
                val found = try this.member_path(p);
                val m = found ?? return fail(span, fmt("unknown variant '{}'", S(p.last())));
                match (m) {
                    .OF(x, n) => {
                        ety = x;
                        name = n;
                    },
                    .GENERIC_ENUM(d, n) => {
                        ety = try this.infer_enum(d, n, null, t, span);
                        name = n;
                    },
                }
            }
        },
    }
    val eid = this.enum_of(ety) ?? return fail(span, fmt("{} has no variants to match", this.ty_name(t)));
    if (ety != t && !(t == ANYERR && this.ei(eid).is_error)) {
        return fail(span, fmt2("this is a {} variant, but the value is a {}", this.ty_name(ety), this.ty_name(t)));
    }
    val idx = this.variant_index(eid, name) ?? return fail(span, fmt2("{} has no variant {}", this.ty_name(ety), S(name)));
    if (this.opts.lsp) {
        this.lsp_variant_use(eid, idx, span);
    }
    val value = *this.ei(eid).values.at(idx);
    val tagt = int_id(this.ei(eid).tag);
    var tag_expr = c;
    // an `error` value is its code already, so any error set's variant can be tested against it
    // (but never counts toward coverage)
    if (t != ANYERR) {
        tag_expr = this.tag_of(eid, c);
    }
    val test = this.ir.binary(binop_ir::EQ, tag_expr, this.ir.int(value, this.ir.ty_of(tag_expr)), BOOL);
    val payload = *(try this.enum_payloads(eid, span)).at(idx);
    var variant: usize? = null;
    if (ety == t) {
        variant = idx;
    }
    // the tag test alone decides a whole-variant pattern of this enum: a match may switch on it
    var case_tag: u32? = null;
    if (variant != null) {
        case_tag = tag_expr;
    }
    val pats = args ?? return { test: test, irrefutable: false, variant: variant, case_tag: case_tag, case_value: value };
    if (payload == null) {
        if (pats.len == 0) {
            return { test: test, irrefutable: false, variant: variant, case_tag: case_tag, case_value: value };
        }
        return fail(span, fmt("{} has no payload", S(name)));
    }
    val pt = payload ?? 0;
    val pc = this.ir.field(c, @cast<u32>(idx) + 1, pt);
    var out: pat_out = any_pat();
    var done = false;
    match (*this.t.get(pt)) {
        .TUPLE(ts, names) => {
            if (pats.len == ts.len && pats.len != 1) {
                val xs = copy ts;
                out = try this.sub_pats(pats, &xs, pc);
                done = true;
            }
        },
        default => {},
    }
    if (!done) {
        if (pats.len != 1) {
            return fail(span, fmt("{} has one payload value", S(name)));
        }
        out = try this.pat_code(pats.at(0), pc, pt);
    }
    val sub_irrefutable = out.irrefutable;
    out.test = this.and_test(test, out.test);
    out.irrefutable = false;
    out.variant = null;
    out.case_tag = null;
    if (sub_irrefutable) {
        out.variant = variant;
        out.case_tag = case_tag;
        out.case_value = value;
    }
    out.bool_val = null;
    return out;
}

// element patterns that must all match; element i is field i of c
attach fn sub_pats(this: checker&, pats: std::vec<pat>&, tys: std::vec<u32>&, c: u32) -> compile_error!pat_out {
    var out = any_pat();
    for (i) in 0..pats.len {
        val et = *tys.at(i);
        val o = try this.pat_code(pats.at(i), this.ir.field(c, @cast<u32>(i), et), et);
        out.test = this.and_test(out.test, o.test);
        for (b&) in o.binds.items() {
            put(&out.binds, *b);
        }
        out.irrefutable = out.irrefutable && o.irrefutable;
    }
    return out;
}
