// The whole program: roots, function bodies, globals, the C main wrapper. A port of the program
// part of bootstrap/check/mod.rs. The result is checker.ir, which a backend turns into code.
use std::mem;

// a generic export fn's instances: one per @instance(T, ...) on it (a type per generic parameter),
// each its own C symbol (sum_i32)
attach fn export_instances(this: checker&, d: u32) -> compile_error!void {
    val it = this.item_of(d);
    val e = this.new_env({ ns: this.dl(d).ns });
    var any = false;
    for (a&) in it.attrs.items() {
        match (a.kind) {
            .BUILTIN(n, g, xs&) => {
                val ap = ptr_of(xs);
                if (n != "instance" || ap == null) {
                    continue;
                }
                var args: std::vec<gval> = {};
                for (ga&) in ap->items() {
                    match (*ga) {
                        .TYPE(x&) => { put(&args, gval::TY(try this.resolve_type(x, e))); },
                        .EXPR(x&) => {
                            match (x.kind) {
                                .PATH(p&) => {
                                    val t: ty = { kind: type_kind::PATH(copy *p), span: x.span };
                                    put(&args, gval::TY(try this.resolve_type(&t, e)));
                                },
                                default => { return fails(x.span, "@instance takes types: @instance(i32)"); },
                            }
                        },
                    }
                }
                val i = try this.fn_inst(d, move args, a.span);
                this.use_fn(i);
                any = true;
            },
            default => {},
        }
    }
    if (!any) {
        return with_help(fails(it.span, "a generic export fn exports the instances it names"), S("name them: @attributes([@instance(i32)]), one type per generic parameter, once per instance"));
    }
    return;
}

val MAIN_HELP: str = "a program starts at fn main() -> void { ... }";

// the program's main, or none; what's named main but can't be it is an error
attach fn find_main(this: checker&) -> compile_error!(u32?) {
    val l = this.ns(0).names.get("main") ?? return null;
    val first = *this.list(*l).at(0);
    val at = this.name_span(this.item_of(first).span, "main");
    val f = this.fn_decl_of(first) ?? return with_help(fails(at, "main has to be a function"), S(MAIN_HELP));
    if (f.extern_abi != null || f.is_export) {
        return with_help(fails(at, "main can't be extern or export: the C name main is the program's entry, which calls this one"), S(MAIN_HELP));
    }
    if (this.fn_generics(first).len > 0) {
        return with_help(fails(at, "main can't be generic: nothing says what its parameters are"), S(MAIN_HELP));
    }
    if (this.list(*l).len > 1) {
        val second = *this.list(*l).at(1);
        val e = fails(this.name_span(this.item_of(second).span, "main"), "a program has one main, and this is another");
        return with_label(e, at, S("the first is here"));
    }
    return first;
}

// every fn waiting to be checked and lowered, and those they use. An error stops only its own
// function: the others are still checked, so one run finds every independent error (--error-limit
// picks how many are shown)
attach fn gen_queued(this: checker&) -> void {
    while (this.queue.len > 0) {
        val i = this.queue.pop() ?? 0;
        val depth = this.ct.len;
        this.gen_fn(i) catch |e| {
            while (this.ct.len > depth) {
                this.ct.pop();
            }
            this.ct_flow = null;
            put(&this.errors, err_diag(&e));
        };
    }
}

// The program's own types and globals are checked used or not, as its fns are (generic ones per
// instance, a package's and an import's when something uses them). Nothing is made of those only
// checked here.
attach fn check_unused(this: checker&) -> void {
    for (di) in 0..this.decls.len {
        val d = @cast<u32>(di);
        val dc = this.dl(d);
        if (dc.imported || dc.parent != null || dc.item.generics.len > 0 || (this.pkg_of(d) ?? "") != (this.opts.lib ?? "")) {
            continue;
        }
        this.check_decl(d) catch |e| {
            put(&this.errors, err_diag(&e)); // (the same as a use's, when one was wrong there too: said once)
        };
    }
}

attach fn check_decl(this: checker&, d: u32) -> compile_error!void {
    val it = this.item_of(d);
    val env = this.new_env({ ns: this.dl(d).ns });
    match (it.kind) {
        .STRUCT(s) => {
            if (s.spec != null) {
                return; // a specialization stands for its arguments' instance
            }
            match (*this.t.get(try this.struct_inst(d, {}, it.span))) {
                .STRUCT(id) => {
                    if (!this.si(id).failed) { // (else it was said where it was used)
                        try this.struct_fields(id, this.name_span(it.span, s.name));
                    }
                },
                default => {},
            }
        },
        .ENUM(e) => {
            match (*this.t.get(try this.enum_inst(d, {}, it.span))) {
                .ENUM(id) => { try this.enum_payloads(id, it.span); },
                default => {},
            }
        },
        .ALIAS(n, t&) => {
            if (!this.aliases.contains(d)) {
                try this.resolve_type(t, env);
            }
        },
        .GLOBAL(l&) => {
            if (l.c_name != null || l.c_get != null || this.global_c.contains(d)) {
                return;
            }
            var saved = new_cx(VOID, env, 0);
            swap(&this.cx, &saved);
            val r = this.global_init(l, it.span);
            swap(&this.cx, &saved);
            try r;
        },
        default => {},
    }
}

// a `use` that names nothing
attach fn check_uses(this: checker&) -> void {
    for (n) in 0..this.nss.len {
        for (up&) in this.ns(@cast<u32>(n)).uses.items() {
            val u = *up;
            for (k) in 1..=u.segs.len {
                if (this.use_target(u, k) != null) {
                    continue;
                }
                var known: std::vec<str> = {};
                match (this.use_target(u, k - 1) ?? found::DECLS(0)) {
                    .NS(m) => { this.ns_names(m, &known); },
                    default => {},
                }
                var whole: std::string = {};
                for (j) in 0..k {
                    if (j > 0) {
                        whole.append("::");
                    }
                    whole.append(u.segs.at(j).name);
                }
                var e = fail(u.span, fmt("there's no {} to use", move whole));
                val near = closest(u.segs.at(k - 1).name, &known);
                if (near) {
                    e = with_help(move e, fmt("did you mean '{}'?", S(near)));
                }
                put(&this.errors, err_diag(&e));
                break;
            }
        }
    }
}

// the type a fn that isn't generic is attached to with `static this`; NO_TY for another fn
attach fn static_type(this: checker&, d: u32) -> u32 {
    match (this.recv_of(d)) {
        .STATIC(pat) => {
            val gps = this.fn_generics(d);
            var binds = none_binds(gps.len);
            return this.recv_pat_type(pat ?? return NO_TY, gps, &binds, this.dl(d).ns) ?? NO_TY;
        },
        default => { return NO_TY; },
    }
}

// fn d again, in the same namespace with the same parameters and result: no call could pick one. (A
// trait's fns and a block's aren't looked at: two traits may each give a type a fn of one name)
attach fn check_twice(this: checker&, d: u32, i: u32) -> compile_error!void {
    val f = this.fn_decl_of(d) ?? return;
    // (one whose C++ calls clang works out where they're made has no signature of its own)
    if (this.dl(d).parent != null || this.cpp_call_attr(d) != null) {
        return;
    }
    var same: std::vec<u32> = {};
    if (f.is_attach) {
        same = this.named(&this.attached, f.name);
    } else {
        same = this.named(&this.ns(this.dl(d).ns).names, f.name);
    }
    val of = this.static_type(d);
    for (o) in same.items() {
        if (o >= d || this.dl(o).ns != this.dl(d).ns || this.dl(o).parent != null) {
            continue;
        }
        val g = this.fn_decl_of(o) ?? continue;
        // (a method and a fn, or static fns of two types, are called in ways that tell them apart)
        if (g.is_attach != f.is_attach || this.static_type(o) != of || this.cpp_call_attr(o) != null || g.body == null || g.spec != null || g.is_comptime || g.is_export || g.params.len != f.params.len || this.fn_generics(o).len > 0) {
            continue;
        }
        val j = this.fn_inst(o, {}, this.item_of(o).span) catch |e| { continue; }; // (said already)
        // (a static fn's receiver isn't among its parameters)
        var eq = this.fi(i).ret == this.fi(j).ret && (this.static_of(d) ?? NO_TY) == (this.static_of(o) ?? NO_TY);
        for (k) in 0..this.fi(i).params.len {
            eq = eq && k < this.fi(j).params.len && this.fi(i).params.at(k).ty == this.fi(j).params.at(k).ty;
        }
        if (eq) {
            val e = fail(this.name_span(this.item_of(d).span, f.name), fmt("'{}' is already here with the same parameters and result", S(f.name)));
            return with_label(e, this.name_span(this.item_of(o).span, f.name), S("the first is here"));
        }
    }
}

// check the whole program from its roots (main, and every non-generic fn) into this.ir
attach fn program(this: checker&) -> compile_error!void {
    val lib = this.opts.lib;
    var main: u32? = null;
    if (lib == null) {
        main = try this.find_main();
        if (main == null && !this.opts.lsp) { // the language server checks a file being written, or a library's
            return with_help(fails(NO_SPAN, "no main function"), S(MAIN_HELP));
        }
    }
    this.unlink_union_globals(); // before any fn or global picks its linkage
    var mi: u32? = null;
    if (main) {
        val m = main;
        val i = try this.fn_inst(m, {}, this.item_of(m).span);
        this.use_fn(i);
        mi = i;
    }
    // an export fn's C name is fixed: taken before the roots below pick generated names (an async
    // fn's helpers, helper_c_name), whichever comes first in the source; an attach fn's carries its
    // receiver's type (Type_name), so it's made now, which names it
    for (di) in 0..this.decls.len {
        val d = @cast<u32>(di);
        val f = this.fn_decl_of(d) ?? continue;
        if (f.is_export && this.fn_generics(d).len == 0) {
            if (f.is_attach) {
                // (one the roots below make: a library's own package's)
                if (lib == null || (this.pkg_of(d) ?? "") == (lib ?? "")) {
                    this.fn_inst(d, {}, this.item_of(d).span) catch |e| { continue; };
                }
                continue;
            }
            val none: std::vec<param_info> = {};
            val no_args: std::vec<gval> = {};
            this.used_c_names.put(f.c_name ?? this.export_c_name(d, f.name, false, &none, &no_args), 1);
        }
    }
    // every non-generic fn is a root, used or not, so its body is always checked (templates are
    // checked per instance, like C++); exported fns have to exist for C anyway. A library only
    // roots its own package
    for (di) in 0..this.decls.len {
        val d = @cast<u32>(di);
        val f = this.fn_decl_of(d) ?? continue;
        var in_trait = false;
        val parent = this.dl(d).parent;
        if (parent) {
            match (this.item_of(parent).kind) {
                .TRAIT(n, fs) => { in_trait = true; },
                default => {},
            }
        }
        var mine = lib == null;
        if (!mine) {
            val pkg = this.pkg_of(d);
            mine = pkg != null && (pkg ?? "") == (lib ?? "");
        }
        if (mine && !((f.is_export || f.unexported) && this.fn_generics(d).len > 0)) {
            for (a&) in this.item_of(d).attrs.items() {
                if (attr_named(a, "instance")) {
                    val e = fail(a.span, S("@instance goes on a generic export fn: it names an instance to export"));
                    put(&this.errors, err_diag(&e));
                }
            }
        }
        if (mine && f.is_export && this.fn_generics(d).len > 0) {
            this.export_instances(d) catch |e| {
                put(&this.errors, err_diag(&e));
            };
            continue;
        }
        if (mine && (f.is_export || (f.body != null && f.spec == null && !f.is_comptime && !in_trait && this.fn_generics(d).len == 0))) {
            val i = this.fn_inst(d, {}, this.item_of(d).span) catch |e| {
                put(&this.errors, err_diag(&e));
                continue;
            };
            this.use_fn(i);
            if (f.body != null && !f.is_export) {
                this.check_twice(d, i) catch |e| {
                    put(&this.errors, err_diag(&e));
                };
            }
        }
    }
    this.check_uses();
    // a library defines every global of its package: a template that a program instantiates may
    // use one the library's own code never does
    if (lib != null) {
        for (di) in 0..this.decls.len {
            val d = @cast<u32>(di);
            var is_global = false;
            match (this.item_of(d).kind) {
                .GLOBAL(l) => { is_global = l.c_get == null; }, // (a C macro read has no storage)
                default => {},
            }
            val pkg = this.pkg_of(d);
            if (is_global && pkg != null && (pkg ?? "") == (lib ?? "")) {
                this.global(d, this.item_of(d).span) catch |e| {
                    put(&this.errors, err_diag(&e));
                    continue;
                };
            }
        }
    }
    // a global placed in a section is a root, read or not: a linker script puts it where something
    // else reads it (a vector table the CPU does)
    for (di) in 0..this.decls.len {
        val d = @cast<u32>(di);
        match (this.item_of(d).kind) {
            .GLOBAL(l) => {
                var placed = false;
                for (a&) in this.item_of(d).attrs.items() {
                    placed = placed || attr_named(a, "section");
                }
                val pkg = this.pkg_of(d);
                val mine = lib == null || (pkg != null && (pkg ?? "") == (lib ?? ""));
                if (placed && mine) {
                    this.global(d, this.item_of(d).span) catch |e| {
                        put(&this.errors, err_diag(&e));
                        continue;
                    };
                }
            },
            default => {},
        }
    }
    this.check_traits();
    this.gen_queued();
    this.check_unused();
    this.gen_queued();
    // what can't change, lent to fns that write through it (lends.volt)
    this.check_lends();
    this.warn_var_params();
    if (this.errors.len > 0) {
        return; // compile() reports this.errors
    }
    // the guard symbol ties a program to the exact library build it was checked against
    val u8t = U8;
    for (g&) in this.opts.guards.items() {
        if (lib != null && (lib ?? "") == g.pkg) {
            put(&this.ir.globals, { name: g.sym, ty: u8t, init: this.ir.int(0, u8t), mutable: false, link: linkage::EXPORTED });
        } else {
            var linked = false;
            for (x&) in this.opts.linked.items() {
                if (*x == g.pkg) {
                    linked = true;
                }
            }
            if (linked) {
                put(&this.ir.globals, { name: g.sym, ty: u8t, init: null, mutable: false, link: linkage::EXTERNAL });
                val gi = @cast<u32>(this.ir.globals.len - 1);
                val at = this.ir.conv(this.ir.addr(this.ir.node(ir_kind::GLOBAL(gi), u8t), this.t.ref_to(u8t)), VOIDPTR);
                var rn = S(g.sym);
                rn.append("_ref");
                put(&this.ir.globals, { name: this.intern(move rn), ty: VOIDPTR, init: at, mutable: false, link: linkage::STATIC, keep: true });
            }
        }
    }
    if (mi) {
        try this.main_wrapper(main ?? 0, mi);
    }
    try this.check_frame_cycles();
    this.warn_frame_moves();
    this.error_table();
}

// int main(int argc, char **argv): set up the runtime, run v_main, turn its result into an exit code
attach fn main_wrapper(this: checker&, main: u32, mi: u32) -> compile_error!void {
    val ret = this.fi(mi).ret;
    val span = this.item_of(main).span;
    val argv_t = this.t.intern(tyk::PTR(this.t.intern(tyk::PTR(U8))));
    var irf: ir_fn = { name: "main", params: {}, ret: I32, link: linkage::EXPORTED, used: true, origin: span, about: "the C entry point: runs main" };
    put(&irf.locals, { name: "argc", ty: I32 });
    put(&irf.locals, { name: "argv", ty: argv_t });
    put(&irf.params, 0);
    put(&irf.params, 1);
    put(&this.ir.fns, bx(move irf));
    val f = @cast<u32>(this.ir.fns.len - 1);
    this.cx = new_cx(I32, 0, f);
    val call = this.call_fn(this.entry_ir(mi), {}, ret);
    // main's result as an int
    var body: std::vec<u32> = {};
    var code: u32 = 0;
    if (ret == VOID) {
        put(&body, call);
        code = this.ir.int(0, I32);
    } else if (this.t.int_of(ret) != null) {
        code = this.ir.conv(call, I32);
    } else {
        var t = VOID;
        var ok = false;
        match (*this.t.get(ret)) {
            .ERR_UNION(e, x) => {
                t = x;
                ok = true;
            },
            default => {},
        }
        if (!ok || (t != VOID && this.t.int_of(t) == null)) {
            return fails(span, "main must return void or an integer");
        }
        val r = this.new_ir_local("_r", ret);
        val c = this.new_ir_local("_code", I32);
        put(&body, this.ir.decl(r.id, call));
        val ec = this.eu_code(ret, r.c);
        val name = this.call_fn(this.err_name_fn(), nodes(ec), CSTR);
        // error: NAME, and where it came from and was passed up (the error return trace)
        val msg = this.ir.rt_call("volt_ert_exit", nodes(name), VOID);
        var good = this.ir.int(0, I32);
        if (t != VOID) {
            good = this.ir.conv(this.ir.field(r.c, 1, t), I32);
        }
        put(&body, this.ir.decl(c.id, null));
        put(&body, this.ir.if_(this.nonzero(ec), this.ir.block(nodes2(msg, this.ir.assign(c.c, this.ir.int(1, I32)))), this.ir.assign(c.c, good)));
        code = c.c;
    }
    if (this.fi(mi).params.len > 0) {
        var at = span;
        match (this.item_of(main).kind) {
            .FN(f&) => { at = f.params.at(0).span.to(f.params.at(f.params.len - 1).span); },
            default => {},
        }
        return with_help(fails(at, "main takes no parameters"), S("the program's arguments are std::process::arg(1), arg(2)..., and std::process::arg_count() counts them"));
    }
    var all: std::vec<u32> = {};
    val argc_g = this.runtime_global("volt_argc", I32);
    val argv_g = this.runtime_global("volt_argv", argv_t);
    put(&all, this.ir.assign(argc_g, this.ir.node(ir_kind::LOCAL(0), I32)));
    put(&all, this.ir.assign(argv_g, this.ir.node(ir_kind::LOCAL(1), argv_t)));
    // Windows: stdin, stdout and stderr in binary mode before anything runs, so bytes are bytes
    if ((this.cfg_given("os") ?? std::process::os()) == "windows") {
        put(&all, this.ir.rt_call("volt_rt_binary_stdio", {}, VOID));
    }
    for (s&) in body.items() {
        put(&all, *s);
    }
    if (this.opts.leak_check && !this.opts.release) {
        val rc = this.new_ir_local("_rc", I32);
        put(&all, this.ir.decl(rc.id, code));
        // a write after free into a block still in the debug allocator's quarantine panics
        put(&all, this.ir.rt_call("volt_rt_quarantine_check", {}, VOID));
        val live = this.runtime_global("volt_live_allocs", USIZE);
        val leak = this.ir.rt_call("volt_dprintf", nodes3(this.ir.int(2, I32), this.ir.node(ir_kind::CSTR("leak: %zu allocation(s) never freed\n"), CSTR), live), I32);
        put(&all, this.ir.if_(this.nonzero(live), this.ir.block(nodes2(leak, this.ir.ret(this.ir.int(102, I32)))), null));
        put(&all, this.ir.ret(rc.c));
    } else {
        put(&all, this.ir.ret(code));
    }
    this.ir.fn_at(f).body = this.ir.block(move all);
    put(&this.ir.order, f);
    put(&this.ir.bodies, f);
}

// a global the runtime defines (declared by the prelude)
attach fn runtime_global(this: checker&, name: str, t: u32) -> u32 {
    for (i) in 0..this.ir.globals.len {
        if (this.ir.globals.at(i).name == name) {
            return this.ir.node(ir_kind::GLOBAL(@cast<u32>(i)), t);
        }
    }
    put(&this.ir.globals, { name: name, ty: t, init: null, mutable: true, link: linkage::EXTERNAL, header: true });
    return this.ir.node(ir_kind::GLOBAL(@cast<u32>(this.ir.globals.len - 1)), t);
}

// Check a fn instance's body into its ir fn. Parameters become locals of the outermost scope; an
// async fn's body becomes the step function of its frame (gen_async).
// an error in a template's body belongs to one instance: say which, and where each template on the
// way asked for the next, back to the first caller that isn't a template (8 at most; a span that
// repeats is labelled once)
attach fn instantiation_chain(this: checker&, idx: u32, e: compile_error) -> compile_error {
    var d = move e;
    var at: u32? = idx;
    var last: span? = null;
    for (k) in 0..8 {
        val i = at ?? break;
        val f = this.fi(i);
        if (this.fn_generics(f.decl).len == 0) {
            break;
        }
        var repeat = false;
        if (last) {
            repeat = last.file == f.used_at.file && last.lo == f.used_at.lo && last.hi == f.used_at.hi;
        }
        if (!repeat) {
            d = with_label(move d, f.used_at, fmt("{} is instantiated here", S(f.name)));
        }
        last = f.used_at;
        at = f.used_in;
    }
    return d;
}

// --backtrace: whether fn decl goes on the call stack a panic lists: not an async fn (v1), nor the
// runtime's own (std's export fns, std::bare's printing, which a panic runs)
attach fn traced_fn(this: checker&, decl: u32, f: fn_decl&) -> bool {
    if (f.is_async) {
        return false;
    }
    if ((this.pkg_of(decl) ?? "") != "std") {
        return true;
    }
    return !f.is_export && this.ns_path(this.dl(decl).ns, "::").as_str() != "std::bare";
}

attach fn gen_fn(this: checker&, idx: u32) -> compile_error!void {
    val inst = this.fi(idx);
    val decl = inst.decl;
    val it = this.item_of(decl);
    val f = this.fn_decl_of(decl) ?? return fails(it.span, "not a function");
    if (f.body == null) {
        return fails(it.span, "no body");
    }
    val body = &f.body.value;
    val irf = inst.ir;
    val ret = inst.ret;
    this.cx = new_cx(ret, inst.env, irf);
    this.cx.body = body_key(BODY_FN, idx);
    if (f.is_async) {
        if (ret == NEVER) {
            return fails(it.span, "an async fn can't return never");
        }
        val step = this.async_step_fn(idx);
        this.cx.irf = step;
        this.cx.frame = idx;
        this.cx.frame_ptr = this.ir.node(ir_kind::LOCAL(0), this.t.ref_to(this.t.intern(tyk::FRAME(idx))));
        this.frame_of(idx); // it has a frame, even with nothing in it
    }
    var stmts: std::vec<u32> = {};
    // --backtrace: a non-async fn enters the call stack a panic lists, and leaves it at every exit
    // (registered first, so it runs after the params' drops); its calls note their sites
    if (this.opts.backtrace && this.traced_fn(decl, f)) {
        put(&stmts, this.ir.rt_call("volt_rt_enter", nodes(this.ir.node(ir_kind::CSTR(inst.name), CSTR)), VOID));
        put(&this.cx.scopes.at(0).exits, exit::LEAVE);
        this.cx.traced = true;
    }
    var param_cs: std::vec<u32> = {};
    var k: usize = 0;
    for (i) in 0..inst.params.len {
        val p = *inst.params.at(i);
        if (p.is_comptime) {
            continue;
        }
        var c: u32 = 0;
        if (p.ty == VOID) {
            c = this.ir.zero(VOID); // an empty pack: nothing to pass
        } else if (f.is_async) {
            // frame fields share one struct with the locals, so they take unique ids too
            c = this.slot(p.name, p.ty);
            put(&param_cs, c);
            k += 1;
        } else {
            val lid = *this.ir.fn_at(irf).params.at(k);
            c = this.ir.node(ir_kind::LOCAL(lid), p.ty);
            k += 1;
        }
        // an odd-width parameter of a fn C (or a binding) calls: its storage's value must be in range
        if (f.is_export || f.extern_abi != null) {
            val ok = this.t.int_of(p.ty);
            if (ok) {
                val k = ok;
                if (k.is_odd()) {
                    val st = int_id(k.storage());
                    val wrapped = this.ir.conv(this.ir.conv(c, st), p.ty);
                    val bad = this.ir.binary(binop_ir::NE, wrapped, c, BOOL);
                    val msg = this.intern(fmt2("argument '{}' is out of {}'s range", S(p.name), S(k.name())));
                    put(&stmts, this.ir.if_(bad, this.ir.panic(msg, this.loc(this.item_of(decl).span)), null));
                }
            }
        }
        var l: local = { c: c, ty: p.ty, mutable: p.mutable, root: p.name, param: true, own: c };
        if (i < 64 && ((inst.ro_texts >> @cast<u32>(i)) & 1) != 0) {
            l.ro = 1; // a std::string a val lent (ro_text_inst)
        }
        // var this takes the receiver by value (it consumes it): that's what its var is for
        if (p.mutable && p.name != "this") {
            put(&this.cx.var_params, { c: c, name: p.name });
        }
        if (this.holds(p.ty)) {
            val rv: reach = { k: @cast<u32>(i), off: 0 }; // what it reaches is parameter i's memory
            l.via = rv;
        }
        if (try this.needs_drop(p.ty)) {
            // by-value params are owned by the callee
            val flag = this.flag_for(c);
            put(&stmts, this.decl_at(flag, this.ir.boolean(true)));
            val d = try this.drop_fn(p.ty);
            put(&this.cx.scopes.at(0).exits, exit::DROP(c, d, flag));
            l.flag = flag;
        }
        this.cx.scopes.at(0).vars.put(p.name, l);
        if (this.opts.lsp) {
            this.lsp_param(decl, p.name, c, p.ty);
        }
    }
    val saved_fn = this.gen_fn_idx;
    this.gen_fn_idx = idx;
    val bc = this.block_code(body) catch |e| {
        this.gen_fn_idx = saved_fn;
        return this.instantiation_chain(idx, copy e);
    };
    this.gen_fn_idx = saved_fn;
    this.note_var_params(decl, f);
    var div = bc.div;
    put(&stmts, bc.c);
    if (!div && this.cx.scopes.at(0).exits.len > 0) {
        // params: deleted when the body finishes without returning
        for (x&) in (try this.scope_exit_code(0, 0, false)).items() {
            put(&stmts, *x);
        }
    }
    if (!div) {
        match (*this.t.get(ret)) {
            .ERR_UNION(e, t) => {
                if (t == VOID) {
                    put(&stmts, this.fn_exit(this.ir.zero(ret), {}, this.ret_slot()));
                    div = true;
                }
            },
            default => {},
        }
    }
    if (!div && ret != VOID) {
        return fail(body.span, fmt2("'{}' can reach its end without returning a {}", S(f.name), this.ty_name(ret)));
    }
    if (f.is_async) {
        if (!div) {
            put(&stmts, this.fn_exit(null, {}, this.ret_slot()));
        }
        return this.gen_async(idx, this.ir.block(move stmts), &param_cs);
    }
    this.ir.fn_at(irf).body = this.ir.block(move stmts);
    put(&this.ir.bodies, irf);
}

// check a whole program (collect every file's items, then generate from the roots): afterwards
// c.errors holds its errors (none: c.ir is the program) and c.warnings its warnings
fn compile(files: std::vec<source_file>&, asts: std::vec<std::vec<item>>&, o: opts) -> std::box<checker> {
    var c = bx(new_checker(files, move o));
    var ok = true;
    for (a&) in asts.items() {
        c.collect(a, 0) catch |e| {
            put(&c.errors, err_diag(&e));
            ok = false;
            break;
        };
    }
    if (ok) {
        c.run_comptime_items() catch |e| {
            put(&c.errors, err_diag(&e));
            ok = false;
        };
    }
    if (ok) {
        c.program() catch |e| {
            put(&c.errors, err_diag(&e));
        };
    }
    return c;
}

// a run's diagnostics (warnings and errors) in source order, each once: a generic fn's come up once
// per instance
fn all_diags(c: checker&) -> std::vec<diag> {
    var all: std::vec<diag> = {};
    for (w&) in c.warnings.items() {
        put(&all, copy *w);
    }
    for (e&) in c.errors.items() {
        put(&all, copy *e);
    }
    sort_diags(&all);
    var out: std::vec<diag> = {};
    for (d&) in all.items() {
        // (the same ones start at the same place, so they're side by side but for others there)
        var seen = false;
        var k = out.len;
        while (k > 0 && !seen && out.at(k - 1).span.file == d.span.file && out.at(k - 1).span.lo == d.span.lo) {
            k -= 1;
            seen = same_span(out.at(k).span, d.span) && out.at(k).msg.as_str() == d.msg.as_str();
        }
        if (!seen) {
            put(&out, copy *d);
        }
    }
    return out;
}

// sort by (file, lo); those that start at one place keep their order
fn sort_diags(out: std::vec<diag>&) -> void {
    out.items().sort_by(|| (a: diag&, b: diag&) -> i32 {
        val x = if (a.span.file != b.span.file) a.span.file else a.span.lo;
        val y = if (a.span.file != b.span.file) b.span.file else b.span.lo;
        if (x < y) {
            return -1;
        }
        return if (x > y) 1 else 0;
    });
}

// ---------- traits and attach blocks ----------

// a trait's fns are signatures only; each attach block names a trait it may use and holds every
// fn the trait requires, taking as many arguments
attach fn check_traits(this: checker&) -> void {
    for (d) in 0..this.decls.len {
        val id = @cast<u32>(d);
        match (this.item_of(id).kind) {
            .TRAIT(n, fs&) => {
                this.check_trait(fs) catch |e| {
                    put(&this.errors, err_diag(&e));
                    continue;
                };
            },
            .ATTACH(tr, target, fs) => {
                this.check_attach_block(id) catch |e| {
                    put(&this.errors, err_diag(&e));
                    continue;
                };
            },
            default => {},
        }
    }
}

attach fn check_trait(this: checker&, fns: std::vec<item>&) -> compile_error!void {
    for (f&) in fns.items() {
        match (f.kind) {
            .FN(fd&) => {
                if (fd.body != null) {
                    return fails(this.name_span(f.span, fd.name), "a trait fn is only a signature; its body goes in each attach block");
                }
            },
            default => {},
        }
    }
}

attach fn check_attach_block(this: checker&, b: u32) -> compile_error!void {
    val ns = this.decls.at(@cast<usize>(b)).ns;
    match (this.item_of(b).kind) {
        .ATTACH(tr&, target&, fs&) => {
            match (tr.kind) {
                .PATH(p&) => {
                    val r = this.block_trait(b) ?? return this.not_a_trait(tr.span, ns, p);
                    try this.visible(r.decl, tr.span);
                    return this.check_required(r.decl, fs, tr.span, p.last(), ns);
                },
                default => {
                    return fails(tr.span, "an attach block names a trait: attach named -> type { ... }");
                },
            }
        },
        default => {},
    }
}

// a closed trait's fn rf (declared in namespace tns) and an attach block's (f, in ns) take the same
// types, where both write them
attach fn same_params(this: checker&, f: item*, rf: fn_decl&, ns: u32, tns: u32, what: std::string&, wanted: span) -> compile_error!void {
    match (f->kind) {
        .FN(g&) => {
            var none: std::vec<gparam> = {};
            var binds = none_binds(0);
            var i: usize = 0;
            var j: usize = 0;
            while (i < g.params.len && j < rf.params.len) {
                if (g.params.at(i).name == "this") {
                    i += 1;
                    continue;
                }
                if (rf.params.at(j).name == "this") {
                    j += 1;
                    continue;
                }
                val p = g.params.at(i);
                val w = rf.params.at(j);
                var got: u32? = null;
                var exp: u32? = null;
                if (p.ty) {
                    got = this.resolve_partial(&p.ty, &none, &binds, ns);
                }
                if (w.ty) {
                    exp = this.resolve_partial(&w.ty, &none, &binds, tns);
                }
                if (got != null && exp != null && (got ?? 0) != (exp ?? 0)) {
                    var msg = fmt3("'{}' takes a {} as argument {}", S(g.name), this.ty_name(got ?? 0), unum(@cast<u64>(j)));
                    msg.append(fmt2(" here but a {} in {}", this.ty_name(exp ?? 0), copy *what).as_str());
                    return with_label(fail(this.name_span(f->span, g.name), move msg), wanted, S("declared here"));
                }
                i += 1;
                j += 1;
            }
        },
        default => {},
    }
}

// the error for an attach block's trait path that names no trait
attach fn not_a_trait(this: checker&, span: span, ns: u32, p: path&) -> compile_error {
    var f: found? = null;
    if (p.segs.len == 1) {
        f = this.lookup(ns, p.segs.at(0).name);
    } else {
        f = this.lookup_path_ns(ns, p);
    }
    match (f ?? found::NS(0)) {
        .DECLS(l) => {
            if (f != null) {
                return fail(span, fmt("'{}' isn't a trait", S(p.last())));
            }
        },
        default => {},
    }
    return this.unknown(span, "trait", ns, p, false);
}

// every fn trait tr declares (but its @optional ones) is among fns (an attach block's, in namespace
// ns, whose trait name, written, is at), taking as many arguments; a @closed trait's blocks hold its
// fns only, taking its parameters' types (a C++ class's virtual method with another self would be no
// override of it)
attach fn check_required(this: checker&, tr: u32, fns: std::vec<item>&, at: span, written: str, ns: u32) -> compile_error!void {
    match (this.item_of(tr).kind) {
        .TRAIT(tname, required&) => {
            // the name the block wrote: a struct marked @attach_as stands for its trait
            var what = fmt("trait '{}'", S(tname));
            if (written != tname) {
                what = fmt("'{}'", S(written));
            }
            var closed = false;
            for (a&) in this.item_of(tr).attrs.items() {
                closed = closed || attr_named(a, "closed");
            }
            for (f&) in fns.items() {
                match (f.kind) {
                    .FN(g&) => {
                        var known = !closed;
                        for (r&) in required.items() {
                            match (r.kind) {
                                .FN(rf&) => { known = known || rf.name == g.name; },
                                default => {},
                            }
                        }
                        if (!known) {
                            return fail(this.name_span(f.span, g.name), fmt2("'{}' isn't one of {}'s functions", S(g.name), S(written)));
                        }
                    },
                    default => {},
                }
            }
            for (r&) in required.items() {
                match (r.kind) {
                    .FN(rf&) => {
                        val wanted = this.name_span(r.span, rf.name);
                        // the block's fns of that name (overloads): one has to take the trait's arguments
                        var first: item* = null;
                        var same: item* = null;
                        var ok = false;
                        for (f&) in fns.items() {
                            match (f.kind) {
                                .FN(g&) => {
                                    if (g.name == rf.name) {
                                        if (first == null) {
                                            first = f;
                                        }
                                        if (arg_count(g) == arg_count(rf) && !ok) {
                                            ok = true;
                                            same = f;
                                        }
                                    }
                                },
                                default => {},
                            }
                        }
                        var optional = false;
                        for (a&) in r.attrs.items() {
                            optional = optional || attr_named(a, "optional");
                        }
                        if (first == null && optional) {
                            continue;
                        }
                        if (first == null) {
                            val msg = fmt2("this attach block is missing fn '{}', which {} requires", S(rf.name), copy what);
                            return with_label(fail(at, msg), wanted, S("required here"));
                        }
                        if (closed && same != null) {
                            try this.same_params(same, rf, ns, this.dl(tr).ns, &what, wanted);
                        }
                        if (!ok) {
                            match (first->kind) {
                                .FN(g&) => {
                                    val msg = fmt4("'{}' takes {} here but {} in {}", S(g.name), args_text(arg_count(g)), args_text(arg_count(rf)), copy what);
                                    return with_label(fail(this.name_span(first->span, g.name), msg), wanted, S("declared here"));
                                },
                                default => {},
                            }
                        }
                    },
                    default => {},
                }
            }
        },
        default => {},
    }
}

// how many arguments a call to f passes: its parameters besides this
fn arg_count(f: fn_decl&) -> u64 {
    var n: u64 = 0;
    for (q&) in f.params.items() {
        if (q.name != "this") {
            n += 1;
        }
    }
    return n;
}

// n arguments, in words
fn args_text(n: u64) -> std::string {
    if (n == 0) {
        return S("no arguments");
    }
    if (n == 1) {
        return S("1 argument");
    }
    return fmt("{} arguments", unum(n));
}
