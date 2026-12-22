// What only libclang can say of a C import: cimport.volt reads the headers' declarations itself, and
// this fills in what it couldn't (an enumerator's value, a type spelled with __typeof__ or a
// length that isn't a number) and works out the object-like macros it didn't, from a parse of the
// same headers with a few declarations of voltc's own per macro (probes).
use std::mem;

// an import's headers as libclang reads them, their top-level declarations by name
struct c_unit {
    tu: clang_tu;
    fns: std::map<str, clang::CXCursor> = {};
    vars: std::map<str, clang::CXCursor> = {};
    typedefs: std::map<str, clang::CXCursor> = {};
    records: std::map<str, clang::CXCursor> = {}; // by tag, the ones defined
    errors: std::map<u32, std::string> = {};      // a probe's line -> clang's first error there
    broken: std::string? = null;                  // clang's first error in the headers, and where
}

val C_UNIT: str = "volt_c_import.c";

// headers (their #include lines, as text) parsed as C of standard, with the probes' text after them;
// none when libclang can't at all. After an error in the headers it reads on, as clang does
// (inside: the probes are in functions, c_inner_probe_text's)
attach fn c_read(this: checker&, src: str, probes: str, standard: str, inside: bool = false) -> c_unit? {
    var args: std::vec<str> = {};
    put(&args, "-x");
    put(&args, "c");
    put(&args, this.intern(fmt("-std={}", S(standard))));
    put(&args, "-w");
    put(&args, "-ferror-limit=0"); // (a probe that isn't C says so, and the rest are read)
    for (f&) in this.opts.pp_flags.items() {
        put(&args, *f);
    }
    var text = S(src);
    text.append(probes);
    // (64: CXTranslationUnit_SkipFunctionBodies)
    var u: c_unit = { tu: clang_parse_opts(C_UNIT, text.as_str(), &args, if (inside) 0 else 64) };
    if (u.tu.tu == null) {
        return null;
    }
    val first = line_count(src) + 1; // the first probe's line
    for (i) in 0..clang::clang_getNumDiagnostics(u.tu.tu) {
        val d = clang::clang_getDiagnostic(u.tu.tu, i);
        if (clang::clang_getDiagnosticSeverity(d) >= 3) {
            var f: clang::CXFile = null;
            var line: u32 = 0;
            clang::clang_getExpansionLocation(clang::clang_getDiagnosticLocation(d), &f, &line, null, null);
            var said = cx_str(clang::clang_getDiagnosticSpelling(d));
            if (f != null && line >= first && ends_with(cx_str(clang::clang_getFileName(f)).as_str(), C_UNIT)) {
                if (u.errors.get(line) == null) {
                    u.errors.put(line, move said);
                }
            } else if (u.broken == null) {
                if (f) {
                    said = fmt3("{}:{}: {}", cx_str(clang::clang_getFileName(f)), unum(@cast<u64>(line)), move said);
                }
                u.broken = move said;
            }
        }
        clang::clang_disposeDiagnostic(d);
    }
    for (c&) in children(u.tu.root()).items() {
        val k = clang::clang_getCursorKind(*c);
        val record = k == clang::CXCursor_StructDecl || k == clang::CXCursor_UnionDecl;
        if ((!record && k != clang::CXCursor_FunctionDecl && k != clang::CXCursor_VarDecl && k != clang::CXCursor_TypedefDecl) || (record && clang::clang_isCursorDefinition(*c) == 0)) {
            continue;
        }
        if (clang::clang_isInvalidDeclaration(*c) != 0) {
            continue; // (one with an error in it: its types are what clang guessed, an int for an unknown name)
        }
        val name = this.intern(cursor_name(*c));
        if (inside && starts_with(name, "volt_in")) {
            for (v&) in vars_in(*c).items() {
                u.vars.put(this.intern(cursor_name(*v)), *v);
            }
            continue;
        }
        var of = &u.records;
        if (k == clang::CXCursor_FunctionDecl) {
            of = &u.fns;
        } else if (k == clang::CXCursor_VarDecl) {
            of = &u.vars;
        } else if (k == clang::CXCursor_TypedefDecl) {
            of = &u.typedefs;
        }
        if (of.get(name) == null) {
            of.put(name, *c);
        }
    }
    return u;
}

// the record type a C name means: a typedef's (canonical) type, or `struct tag`'s definition
attach fn record_type(this: c_unit&, c_name: str) -> clang::CXType? {
    if (starts_with(c_name, "struct ") || starts_with(c_name, "union ")) {
        val at: usize = if (c_name[0] == 's') 7 else 6;
        return clang::clang_getCursorType(*(this.records.get(c_name[at..c_name.len]) ?? return null));
    }
    return clang::clang_getCanonicalType(clang::clang_getTypedefDeclUnderlyingType(*(this.typedefs.get(c_name) ?? return null)));
}

// a C type libclang gives, as the import's parser reads one: a typedef of the headers' by its name,
// any other type by what it is; none for one it has no name for (an anonymous struct)
attach fn cx_ctype(this: checker&, t: clang::CXType, d: cdecls&, depth: u32) -> ctype? {
    if (depth > 24) {
        return null;
    }
    if (t.kind == clang::CXType_Elaborated) {
        return this.cx_ctype(clang::clang_Type_getNamedType(t), d, depth + 1);
    }
    if (t.kind == clang::CXType_Typedef) {
        val decl = clang::clang_getTypeDeclaration(t);
        val n = cursor_name(decl);
        if (known_typedef(n.as_str()) != null || d.typedefs.get(n.as_str()) != null) {
            return ctype::NAMED(this.intern(copy n));
        }
        return this.cx_ctype(clang::clang_getTypedefDeclUnderlyingType(decl), d, depth + 1);
    }
    val ct = clang::clang_getCanonicalType(t);
    val k = ct.kind;
    if (k == clang::CXType_Void) {
        return ctype::VOID;
    }
    if (k == clang::CXType_Bool) {
        return ctype::BOOL;
    }
    if (k == clang::CXType_Char_S || k == clang::CXType_Char_U) {
        return ctype::CHAR;
    }
    if (k == clang::CXType_LongDouble) {
        return ctype::LDOUBLE;
    }
    if (k == clang::CXType_Float) {
        return ctype::PRIM("f32");
    }
    if (k == clang::CXType_Double) {
        return ctype::PRIM("f64");
    }
    if (k == clang::CXType_Float16) {
        return ctype::PRIM("f16");
    }
    if (k == clang::CXType_Float128) {
        return ctype::PRIM("f128");
    }
    if (k == clang::CXType_Complex) {
        val ek = clang::clang_getCanonicalType(clang::clang_getElementType(ct)).kind;
        if (ek == clang::CXType_Float) {
            return ctype::COMPLEX("float");
        }
        if (ek == clang::CXType_Double) {
            return ctype::COMPLEX("double");
        }
        if (ek == clang::CXType_LongDouble) {
            return ctype::COMPLEX("long double");
        }
        return null;
    }
    // (the type as it's written from here on, so what it's made of keeps its typedef names)
    var w = t;
    if (w.kind != k) {
        w = ct;
    }
    if (k == clang::CXType_Pointer) {
        val inner = this.cx_ctype(clang::clang_getPointeeType(w), d, depth + 1) ?? return ctype::PTR(bx(ctype::BAD));
        return ctype::PTR(bx(move inner));
    }
    if (k == clang::CXType_ConstantArray || k == clang::CXType_IncompleteArray) {
        val inner = this.cx_ctype(clang::clang_getArrayElementType(w), d, depth + 1) ?? return null;
        var len: u64? = null;
        if (k == clang::CXType_ConstantArray) {
            len = @cast<u64>(clang::clang_getArraySize(ct));
        }
        return ctype::ARRAY(bx(move inner), len);
    }
    if (k == clang::CXType_Vector) {
        val inner = this.cx_ctype(clang::clang_getElementType(w), d, depth + 1) ?? return null;
        val size = clang::clang_Type_getSizeOf(ct);
        if (size <= 0) {
            return null;
        }
        return ctype::VECTOR(bx(move inner), @cast<u64>(size));
    }
    if (k == clang::CXType_FunctionProto || k == clang::CXType_FunctionNoProto) {
        var ps: std::vec<ctype> = {};
        val n = clang::clang_getNumArgTypes(w);
        for (i) in 0..n {
            put(&ps, this.cx_ctype(clang::clang_getArgType(w, @cast<u32>(i)), d, depth + 1) ?? return null);
        }
        val r = this.cx_ctype(clang::clang_getResultType(w), d, depth + 1) ?? return null;
        // (int f() says nothing of its parameters: clang calls it variadic)
        return ctype::FUNC(move ps, bx(move r), k == clang::CXType_FunctionProto && clang::clang_isFunctionTypeVariadic(ct) != 0);
    }
    if (k == clang::CXType_Atomic) {
        val inner = this.cx_ctype(clang::clang_Type_getValueType(ct), d, depth + 1) ?? return null;
        match (inner) {
            .STRUCT(tag) => { return null; }, // (C may pad it: specs_in)
            default => { return inner; },
        }
    }
    if (k == clang::CXType_Record || k == clang::CXType_Enum) {
        val decl = clang::clang_getTypeDeclaration(ct);
        val tag = cursor_name(decl);
        if (tag.len() == 0 || clang::clang_Cursor_isAnonymous(decl) != 0) {
            return null;
        }
        // (one with no tag goes by its typedef's name: typedef struct { ... } point_t)
        val tn = this.intern(type_spelling(clang::clang_getCursorType(decl)));
        val own = d.typedefs.get(tn);
        if (own != null && nameless(own ?? return null)) {
            return ctype::NAMED(tn);
        }
        if (k == clang::CXType_Enum) {
            return ctype::ENUM(this.intern(move tag));
        }
        return ctype::STRUCT(this.intern(move tag));
    }
    // an integer: by its size and sign
    val size = clang::clang_Type_getSizeOf(ct);
    val signed_ = k == clang::CXType_SChar || k == clang::CXType_Short || k == clang::CXType_Int || k == clang::CXType_Long || k == clang::CXType_LongLong || k == clang::CXType_Int128 || k == clang::CXType_WChar;
    val unsigned_ = k == clang::CXType_UChar || k == clang::CXType_UShort || k == clang::CXType_UInt || k == clang::CXType_ULong || k == clang::CXType_ULongLong || k == clang::CXType_UInt128;
    if (!signed_ && !unsigned_) {
        return null;
    }
    val ss: str[5] = { "i8", "i16", "i32", "i64", "i128" };
    val us: str[5] = { "u8", "u16", "u32", "u64", "u128" };
    var at: usize = 0;
    var n: i64 = 1;
    while (n < size && at < 4) {
        n *= 2;
        at += 1;
    }
    if (signed_) {
        return ctype::PRIM(ss[at]);
    }
    return ctype::PRIM(us[at]);
}

// is t a struct, union or enum with no tag (the parser made one up)?
fn nameless(t: ctype&) -> bool {
    match (*t) {
        .STRUCT(tag) => { return tag.len > 0 && tag[0] == '#'; },
        .ENUM(tag) => { return tag.len > 0 && tag[0] == '#'; },
        default => { return false; },
    }
}

// is there a type in t the import's parser couldn't read?
fn has_bad(t: ctype&) -> bool {
    match (*t) {
        .BAD => { return true; },
        .PTR(x) => { return has_bad(&*x); },
        .ARRAY(x, n) => { return has_bad(&*x); },
        .FUNC(ps&, r, va) => {
            for (p&) in ps.items() {
                if (has_bad(p)) {
                    return true;
                }
            }
            return has_bad(&*r);
        },
        default => { return false; },
    }
}

// ---------- probes ----------

// what a macro (or an enumerator) voltc couldn't work out turned out to be
enum c_reading {
    NUM: cnum,           // a constant
    TEXT: std::string,   // a string constant
    TYPE: ctype,         // a type
    VALUE: ctype,        // a value of this type C reads each time it's used
    POINTER: ctype,      // the same, C's pointer to an array or a function
    KEPT: ctype,         // the same, of constant compound literals: C keeps them in a static object
    PLACE: ctype,        // the same, but a place that can be assigned (errno)
    NOTHING: std::string // none of these, and why
}

val PROBE_LINES: u32 = 4;

// #defines giving every macro names reach the body it has in $CC's preprocessor (d.macros): libclang
// reads the headers as clang does, and a check for the compiler (__GNUC__ >= 5) can say otherwise
fn c_redefined(d: cdecls&, names: std::vec<str>&) -> std::string {
    var text = S("");
    for (n) in names.items() {
        text.append(n);
        text.push(' ');
    }
    var out = S("");
    for (n) in c_reached(d, text.as_str()).items() {
        out.append(fmt2("#undef {}\n#define {}\n", S(n), S(*(d.macros.get(n) ?? continue))).as_str());
    }
    return out;
}

fn line_count(s: str) -> u32 {
    var n: u32 = 0;
    for (c) in s {
        if (c == '\n') {
            n += 1;
        }
    }
    return n;
}

// four declarations per name, a line each: a pointer to its type (a macro that's a type too), its
// value, the type it is, and its address. The first is number `from`
fn c_probe_text(names: std::vec<str>&, from: usize) -> std::string {
    var out = S("");
    for (i) in 0..names.len {
        val n = *names.at(i);
        val k = unum(@cast<u64>(from + i));
        out.append(fmt2("__typeof__({}) *volt_mt{};\n", S(n), copy k).as_str());
        out.append(fmt2("static const __auto_type volt_mv{} = {};\n", copy k, S(n)).as_str());
        out.append(fmt2("typedef {} volt_my{};\n", S(n), copy k).as_str());
        out.append(fmt2("__typeof__(&({})) volt_ma{};\n", S(n), copy k).as_str());
    }
    return out;
}

// the probes of some names after the C text src. They're there twice, with clang's own macros and then
// with those $CC has: $CC's can be what clang can't read (gcc's 1.0f32)
struct c_probes {
    text: std::string = {};
    first: u32 = 0;       // the line of the first name's, with clang's macros
    second: u32? = null;  // with $CC's
}

fn c_probes_of(d: cdecls&, src: str, names: std::vec<str>&) -> c_probes {
    var p: c_probes = { text: c_probe_text(names, 0), first: line_count(src) + 1 };
    val own = c_redefined(d, names);
    if (own.len() > 0) {
        p.text.append(own.as_str());
        p.second = p.first + line_count(p.text.as_str());
        p.text.append(c_probe_text(names, names.len).as_str());
    }
    return p;
}

// what clang makes of names' probes
attach fn c_readings(this: checker&, d: cdecls&, u: c_unit&, names: std::vec<str>&, p: c_probes&) -> std::vec<c_reading> {
    var out: std::vec<c_reading> = {};
    for (i) in 0..names.len {
        val at = @cast<u32>(i) * PROBE_LINES;
        val second = p.second;
        if (second) {
            if (u.errors.get(second + at) == null) {
                put(&out, this.c_reading_of(d, u, unum(@cast<u64>(names.len + i)), second + at, true));
                continue;
            }
        }
        put(&out, this.c_reading_of(d, u, unum(@cast<u64>(i)), p.first + at, second == null));
    }
    return out;
}

// names' probes on the same lines as c_probe_text's, each name's in a function: what only one can have
// (needs_function) isn't a type, nor a constant
fn c_inner_probe_text(names: std::vec<str>&) -> std::string {
    var out = S("");
    for (i) in 0..names.len {
        val n = *names.at(i);
        val k = unum(@cast<u64>(i));
        out.append(fmt3("static void volt_in{}(void) {{ __typeof__({}) *volt_mt{};\n", copy k, S(n), copy k).as_str());
        out.append(fmt2("static const __auto_type volt_mv{} = {};\n\n", copy k, S(n)).as_str());
        out.append(fmt2("__typeof__(&({})) volt_ma{}; }}\n", S(n), copy k).as_str());
    }
    return out;
}

// the readings in got of the macros only a function can have, worked out in one; gives those macros
attach fn c_inner_readings(this: checker&, d: cdecls&, u: c_unit&, src: str, names: std::vec<str>&, p: c_probes&, got: std::vec<c_reading>&) -> std::map<str, bool> {
    var out: std::map<str, bool> = {};
    var at: std::vec<usize> = {};
    var some: std::vec<str> = {};
    for (i) in 0..names.len {
        val said = u.errors.get((p.second ?? p.first) + @cast<u32>(i) * PROBE_LINES) ?? continue;
        if (needs_function(said.as_str())) {
            put(&at, i);
            put(&some, *names.at(i));
        }
    }
    if (at.len == 0) {
        return out;
    }
    var text = c_redefined(d, &some);
    val first = line_count(src) + line_count(text.as_str()) + 1;
    text.append(c_inner_probe_text(&some).as_str());
    var inner = this.c_read(src, text.as_str(), this.c_import_std, true) ?? return out;
    for (i) in 0..at.len {
        out.put(*some.at(i), true);
        *got.at(*at.at(i)) = this.c_reading_of(d, &inner, unum(@cast<u64>(i)), first + @cast<u32>(i) * PROBE_LINES, false);
    }
    return out;
}

// why clang has nothing for a name: the header's first error, when it has one
attach fn no_reading(this: c_unit&) -> std::string {
    if (this.broken == null) {
        return S("clang can't read it");
    }
    return fmt("clang says of the header: {}", copy this.broken ?? S(""));
}

// (known: clang's macros are $CC's, so the value it works out is too)
attach fn c_reading_of(this: checker&, d: cdecls&, u: c_unit&, k: std::string, line: u32, known: bool) -> c_reading {
    val bad = u.errors.get(line);
    if (bad) {
        return c_reading::NOTHING(fmt("clang says: {}", copy *bad));
    }
    // (no error of the probe's own: what it names has one in the header)
    val tv = u.vars.get(fmt("volt_mt{}", copy k).as_str()) ?? return c_reading::NOTHING(u.no_reading());
    val t = clang::clang_getPointeeType(clang::clang_getCursorType(*tv));
    val ct = clang::clang_getCanonicalType(t);
    val as_type = u.typedefs.get(fmt("volt_my{}", copy k).as_str());
    if (as_type != null && u.errors.get(line + 2) == null) {
        val y = this.cx_ctype(t, d, 0) ?? return c_reading::NOTHING(fmt("it's a type Volt has none for ({})", type_spelling(ct)));
        return c_reading::TYPE(move y);
    }
    val vv = u.vars.get(fmt("volt_mv{}", copy k).as_str());
    if (known && vv != null && u.errors.get(line + 1) == null) {
        val c = this.c_constant(*(vv ?? @panic("volt_mv")), d);
        if (c) {
            return copy c;
        }
    }
    // an array or function is the pointer C makes of it
    var rt: ctype? = this.cx_ctype(t, d, 0);
    var decays = false;
    if (ct.kind == clang::CXType_ConstantArray || ct.kind == clang::CXType_IncompleteArray) {
        val e = this.cx_ctype(clang::clang_getArrayElementType(ct), d, 0) ?? ctype::BAD;
        rt = ctype::PTR(bx(move e));
        decays = true;
    } else if (ct.kind == clang::CXType_FunctionProto || ct.kind == clang::CXType_FunctionNoProto) {
        rt = ctype::PTR(bx(copy rt ?? ctype::BAD));
        decays = true;
    }
    val r = rt ?? return c_reading::NOTHING(fmt("it's a {}, which Volt has no type for", type_spelling(ct)));
    // a pointer to what's gone once the C function reading it returns, unless it's constant literals,
    // which outlive it in a static object
    val dies = c_dies(*tv, false, false);
    if (dies.what.len() > 0 && points(ct)) {
        if (dies.fixed && !holds(ct) && u.errors.get(line + 1) == null) {
            return c_reading::KEPT(move r);
        }
        return c_reading::NOTHING(fmt("it points to {}, which is gone once the C function reading it returns: make one in Volt", copy dies.what));
    }
    // (a compound literal is a place too, but one of that C function's: only numbers and pointers
    // of the header's are places here)
    val scalar = ct.kind == clang::CXType_Pointer || ct.kind == clang::CXType_Enum || (ct.kind >= clang::CXType_Bool && ct.kind <= clang::CXType_Double);
    if (decays) {
        return c_reading::POINTER(move r);
    }
    val local = c_dies(*tv, true, false);
    if (scalar && u.errors.get(line + 3) == null && clang::clang_isConstQualifiedType(t) == 0 && local.what.len() == 0) {
        return c_reading::PLACE(move r);
    }
    return c_reading::VALUE(move r);
}

// what C's own memory for one function call has, that a value pointing at it would leave with
struct c_local {
    what: std::string = {}; // ("": nothing)
    fixed: bool = false;    // compound literals of const types only
}

// what in the C expression under c (a probe's __typeof__) is gone when the function evaluating it
// returns, and its value may point at: a compound literal's address, or an array one; an array of a
// struct returned by value; alloca's memory; a variable of the expression's own. held: c's own
// address is part of the value; aside: c is a call's argument, or a statement before the value,
// where the address of a variable is usually for something else
fn c_dies(c: clang::CXCursor, held: bool, aside: bool) -> c_local {
    val k = clang::clang_getCursorKind(c);
    val t = clang::clang_getCanonicalType(clang::clang_getCursorType(c));
    val array = t.kind == clang::CXType_ConstantArray || t.kind == clang::CXType_IncompleteArray;
    var on = held;
    var by = aside;
    var found: c_local = {};
    if (k == clang::CXCursor_CompoundLiteralExpr) {
        if (held || array) {
            // (an array's const is its elements', which clang has on either)
            var e = t;
            var fixed = clang::clang_isConstQualifiedType(e) != 0;
            while (e.kind == clang::CXType_ConstantArray) {
                e = clang::clang_getCanonicalType(clang::clang_getArrayElementType(e));
                fixed = fixed || clang::clang_isConstQualifiedType(e) != 0;
            }
            found = { what: fmt("a compound literal ({})", type_spelling(t)), fixed: fixed };
        }
        on = false;
    } else if (k == clang::CXCursor_InitListExpr) {
        on = false;
    } else if (k == clang::CXCursor_CallExpr) {
        val f = cursor_name(c);
        if (held && t.kind == clang::CXType_Record) {
            return { what: fmt2("the {} {} returns", type_spelling(t), copy f) };
        }
        if (starts_with(f.as_str(), "__builtin_alloca") || f.as_str() == "alloca" || f.as_str() == "_alloca") {
            return { what: S("alloca's memory") };
        }
        on = false;
        by = true;
    } else if (k == clang::CXCursor_MemberRefExpr) {
        on = held || array;
    } else if (k == clang::CXCursor_DeclRefExpr) {
        val v = clang::clang_getCursorReferenced(c);
        val own = clang::clang_getCursorKind(clang::clang_getCursorSemanticParent(v)) == clang::CXCursor_FunctionDecl;
        if (own && !aside && (held || array) && clang::clang_Cursor_getStorageClass(v) != clang::CX_SC_Static) {
            return { what: fmt("the macro's variable {}", cursor_name(c)) };
        }
    }
    val under_c = children(c);
    for (i) in 0..under_c.len {
        val x = under_c.at(i);
        var under = on;
        if (k == clang::CXCursor_CompoundStmt && i + 1 < under_c.len) {
            under = false; // (({ ...; x; }) is x)
            by = true;
        } else if (k == clang::CXCursor_CompoundStmt) {
            by = aside;
        }
        val xt = clang::clang_getCanonicalType(clang::clang_getCursorType(*x));
        if (k == clang::CXCursor_UnaryOperator && t.kind == clang::CXType_Pointer) {
            // (&x, not *p or p++)
            under = clang::clang_equalTypes(clang::clang_getCanonicalType(clang::clang_getPointeeType(t)), xt) != 0;
        } else if (xt.kind == clang::CXType_Pointer && k != clang::CXCursor_ParenExpr && k != clang::CXCursor_VarDecl) {
            under = false; // (p->m, p[i]: where p points)
        }
        val g = c_dies(*x, under, by);
        if (g.what.len() > 0) {
            found.fixed = g.fixed && (found.fixed || found.what.len() == 0);
            found.what = copy g.what;
        }
    }
    return found;
}

// does clang's error for an expression say only a function can have it: a statement expression, or a
// compound literal of what isn't constant?
fn needs_function(said: str) -> bool {
    return contains(said, "not a compile-time constant") || contains(said, "not allowed at file scope");
}

// the variable declaration c, or those of the function c
fn vars_in(c: clang::CXCursor) -> std::vec<clang::CXCursor> {
    var out: std::vec<clang::CXCursor> = {};
    if (clang::clang_getCursorKind(c) == clang::CXCursor_VarDecl) {
        put(&out, c);
        return out;
    }
    for (b&) in children(c).items() {
        if (clang::clang_getCursorKind(*b) != clang::CXCursor_CompoundStmt) {
            continue;
        }
        for (s&) in children(*b).items() {
            for (v&) in children(*s).items() {
                if (clang::clang_getCursorKind(*v) == clang::CXCursor_VarDecl) {
                    put(&out, *v);
                }
            }
        }
    }
    return out;
}

// is t a pointer or an array, or a struct with one in it?
fn points(t: clang::CXType) -> bool {
    return t.kind == clang::CXType_Pointer || t.kind == clang::CXType_ConstantArray || t.kind == clang::CXType_IncompleteArray || holds(t);
}

// is t a struct or union with a pointer in it?
fn holds(t: clang::CXType) -> bool {
    if (t.kind != clang::CXType_Record) {
        return false;
    }
    for (f&) in children(clang::clang_getTypeDeclaration(t)).items() {
        if (clang::clang_getCursorKind(*f) == clang::CXCursor_FieldDecl) {
            var x = clang::clang_getCanonicalType(clang::clang_getCursorType(*f));
            while (x.kind == clang::CXType_ConstantArray) {
                x = clang::clang_getCanonicalType(clang::clang_getArrayElementType(x));
            }
            if (x.kind == clang::CXType_Pointer || holds(x)) {
                return true;
            }
        }
    }
    return false;
}

// the constant v is initialized with, when clang works it out as a number or a string
attach fn c_constant(this: checker&, v: clang::CXCursor, d: cdecls&) -> c_reading? {
    val e = clang::clang_Cursor_Evaluate(v);
    if (e == null) {
        return null;
    }
    var out: c_reading? = null;
    val kind = clang::clang_EvalResult_getKind(e);
    val t = this.cx_ctype(clang::clang_getCursorType(v), d, 0);
    if (t != null) {
        val ty = t ?? ctype::BAD;
        var tn = d.number_type(&ty) ?? "";
        match (*(d.chase(&ty) ?? &ty)) {
            .ENUM(tag) => { tn = "i32"; },
            .LDOUBLE => { tn = "f64"; },
            default => {},
        }
        if (kind == clang::CXEval_Int && tn.len > 0) {
            var x: i128 = @cast<i128>(clang::clang_EvalResult_getAsLongLong(e));
            if (clang::clang_EvalResult_isUnsignedInt(e) != 0) {
                x = @cast<i128>(clang::clang_EvalResult_getAsUnsigned(e));
            }
            val n = cast_num(cint(x, false, true), tn);
            if (n) {
                out = c_reading::NUM(n);
            }
        } else if (kind == clang::CXEval_Float && tn.len > 0) {
            val n = cast_num(cfloat(clang::clang_EvalResult_getAsDouble(e)), tn);
            if (n) {
                out = c_reading::NUM(n);
            }
        } else if (kind == clang::CXEval_StrLiteral) {
            var chars = false; // (not a wide one's)
            match (ty) {
                .PTR(x) => {
                    match (*(d.chase(&*x) ?? &*x)) {
                        .CHAR => { chars = true; },
                        default => {},
                    }
                },
                default => {},
            }
            val s = clang::clang_EvalResult_getAsStr(e);
            if (chars && s != null) {
                val p = @cast<u8*>(s ?? "");
                out = c_reading::TEXT(S(@cast<str>(@slice(p, strlen(@cast<cstr>(p))))));
            }
        }
    }
    clang::clang_EvalResult_dispose(e);
    return out;
}

// the object-like #defines libclang has to work out, less the ones naming something the import has:
// a variable's or a constant's other name (c_items), and a function's (c_items too) or a macro's,
// called by either (Windows' MessageBox is MessageBoxA)
attach fn c_drop_named(this: checker&, d: cdecls&) -> void {
    if (d.probes.len == 0) {
        return;
    }
    // 1: a variable, 2: a function, 3: called per use, 4: another (a type, an array of no size)
    var what: std::map<str, u8> = {};
    for (v&) in d.vars.items() {
        var kind: u8 = 1;
        if (d.sizeless(&v.ty)) {
            kind = 4;
        }
        what.put(v.name, kind);
    }
    for (v&) in d.hidden_vars.items() {
        what.put(v.name, 1);
    }
    for (n) in d.typedef_order.items() {
        what.put(n, 4);
    }
    for (f&) in d.hidden_fns.items() {
        what.put(f.name, 3);
    }
    for (n) in d.fn_macros.items() {
        what.put(n, 3);
    }
    for (f&) in d.fns.items() {
        what.put(f.name, 2);
    }
    var other: std::map<str, str> = {};
    for (a&) in d.var_aliases.items() {
        match (*a.body.at(0)) {
            .ID(x) => { other.put(a.name, x); },
            default => {},
        }
    }
    var left: std::vec<str> = {};
    for (n) in d.probes.items() {
        if (what.get(n) != null) {
            continue; // (a declaration's own name wins: #define fopen fopen64)
        }
        var at = n;
        for (k) in 0..8 {
            at = *(other.get(at) ?? break);
        }
        val w = what.get(at);
        if (at == n || w == null || *(w ?? continue) == 4) {
            put(&left, n);
        } else if (*(w ?? continue) == 2) {
            put(&d.fn_aliases, (n, at));
        } else if (*(w ?? continue) == 3) {
            put(&d.fn_macros, n);
        }
    }
    d.probes = move left;
}

// libclang's view of import res's headers, with what the parser and c_macros couldn't read of them
// put in d: types (c_fill), enumerators' values, the macros left. None when libclang can't read them
attach fn c_ask(this: checker&, d: cdecls&, res: c_imported&) -> c_unit? {
    var src = S("");
    for (inc&) in res.includes.items() {
        src.append(inc.as_str());
        src.push('\n');
    }
    var names = copy d.probes;
    val macros = names.len;
    for (e&) in d.enums.items() {
        for (i) in 0..e.names.len {
            if (*e.values.at(i) == null) {
                put(&names, *e.names.at(i));
            }
        }
    }
    val probes = c_probes_of(d, src.as_str(), &names);
    var u = this.c_read(src.as_str(), probes.text.as_str(), this.c_import_std) ?? return null;
    if (d.unread) {
        this.c_fill(d, &u);
    }
    var got = this.c_readings(d, &u, &names, &probes);
    val within = this.c_inner_readings(d, &u, src.as_str(), &names, &probes, &got);
    for (i) in 0..macros {
        val n = *names.at(i);
        val inner = within.get(n) != null;
        match (*got.at(i)) {
            .NUM(v) => { put(&d.consts, { name: n, v: v }); },
            .TEXT(s) => { put(&d.str_consts, { name: n, text: this.intern(copy s) }); },
            .TYPE(t&) => {
                put(&d.typedef_order, n);
                d.typedefs.put(n, copy *t);
            },
            .VALUE(t&) => { put(&d.reads, { name: n, ty: copy *t, how: "r", inner: inner }); },
            .POINTER(t&) => { put(&d.reads, { name: n, ty: copy *t, how: "a", inner: inner }); },
            .KEPT(t&) => { put(&d.reads, { name: n, ty: copy *t, how: "k" }); },
            .PLACE(t&) => { put(&d.reads, { name: n, ty: copy *t, how: "l", inner: inner }); },
            .NOTHING(why) => { d.whys.put(n, this.intern(copy why)); },
        }
    }
    var at = macros;
    for (e&) in d.enums.items() {
        for (i) in 0..e.names.len {
            if (*e.values.at(i) != null) {
                continue;
            }
            match (*got.at(at)) {
                .NUM(v) => {
                    *e.values.at(i) = v.v;
                    put(&d.consts, { name: *e.names.at(i), v: enumerator(v.v), in_enum: e.tag });
                },
                default => {},
            }
            at += 1;
        }
    }
    return u;
}

// why C import namespace ns has no name, when its headers do have it (or can't be read: an error in
// one may be why): a macro that's no value, a type Volt has none for
attach fn c_why(this: checker&, ns: u32, name: str) -> str? {
    // (several imports can have one namespace)
    var why: str? = null;
    for (k) in 0..this.c_ctxs.len {
        if (this.c_ctxs.at(k).ns == ns && (why ?? "") == "") {
            why = this.c_why_in(k, name);
        }
    }
    return why;
}

attach fn c_why_in(this: checker&, k: usize, name: str) -> str? {
    val x = this.c_ctxs.at(k);
    var cn = name;
    if (name.len > 1 && name[name.len - 1] == '_' && is_keyword(name[0..name.len - 1])) {
        cn = name[0..name.len - 1];
    }
    val known = x.d.whys.get(cn);
    if (known) {
        return *known;
    }
    var names: std::vec<str> = {};
    put(&names, cn);
    val probes = c_probes_of(&x.d, x.src.as_str(), &names);
    val u = this.c_read(x.src.as_str(), probes.text.as_str(), x.standard) ?? return null;
    var why = S("");
    if (u.errors.get(probes.first) == null || u.errors.get(probes.second ?? probes.first) == null) {
        // (C has it, of a type Volt has none for)
        val got = this.c_readings(&x.d, &u, &names, &probes);
        match (*got.at(0)) {
            .NOTHING(w) => { why = copy w; },
            default => {},
        }
    }
    if (why.len() == 0 && u.broken != null) {
        why = u.no_reading();
    }
    x.d.whys.put(this.intern(S(cn)), this.intern(copy why));
    return *(x.d.whys.get(cn) ?? return null);
}

// how to reach member name of the C struct sid, which has it and Volt can't: C's to read and write
// (a bitfield, T f[], a type Volt has none for)
attach fn c_member_why(this: checker&, sid: u32, name: str) -> std::string? {
    val ns = this.decls.at(@cast<usize>(this.si(sid).decl)).ns;
    val k = this.c_ctx_of(ns) ?? return null;
    val x = this.c_ctxs.at(k);
    val own = last_part(this.si(sid).name, this.si(sid).name);
    val get = fmt2("{}_get_{}", copy own, S(name));
    if (x.ns == ns && this.lookup(ns, get.as_str()) != null) {
        return fmt3("C reads and writes it: {} and {}_set_{}, given the struct's address", copy get, copy own, S(name));
    }
    for (s&) in x.d.structs.items() {
        if ((*(x.names.get(s.tag) ?? continue)) != own.as_str()) {
            continue;
        }
        if (s.fields) {
            for (f&) in s.fields.items() {
                if (f.name == name) {
                    return S("it's there, of a type Volt has none for: C can read it (in a function of your own, in a header)");
                }
            }
        }
    }
    return null;
}

// ---------- what the parser left ----------

// d's declarations with a type the import's parser couldn't read, as libclang reads them: a typedef,
// a struct's member, a variable, a function; and the ones it couldn't read at all
attach fn c_fill(this: checker&, d: cdecls&, u: c_unit&) -> void {
    for (e) in u.typedefs.iter() {
        val name = *e.key;
        if (starts_with(name, "volt_my")) {
            continue;
        }
        val have = d.typedefs.get(name);
        if (have != null && !has_bad(have ?? continue)) {
            continue;
        }
        val t = this.cx_ctype(clang::clang_getTypedefDeclUnderlyingType(*e.value), d, 0) ?? continue;
        if (have == null) {
            put(&d.typedef_order, name);
        }
        d.typedefs.put(name, move t);
    }
    for (s&) in d.structs.items() {
        var bad = false;
        if (s.fields) {
            for (f&) in s.fields.items() {
                bad = bad || (!f.placeholder && (f.name.len == 0 || has_bad(&f.ty)));
            }
        }
        if (bad) {
            this.c_fill_struct(d, u, s);
        }
    }
    for (v&) in d.vars.items() {
        if (has_bad(&v.ty)) {
            val c = u.vars.get(v.name) ?? continue;
            v.ty = this.cx_ctype(clang::clang_getCursorType(*c), d, 0) ?? continue;
        }
    }
    var known: std::map<str, bool> = {};
    for (f&) in d.fns.items() {
        known.put(f.name, true);
        var bad = has_bad(&f.ret);
        for (p&) in f.params.items() {
            bad = bad || has_bad(&p.ty);
        }
        if (bad) {
            val c = u.fns.get(f.name) ?? continue;
            val g = this.c_fn(d, *c) ?? continue;
            f.params = copy g.params;
            f.ret = copy g.ret;
            f.variadic = g.variadic;
        }
    }
    for (e) in u.fns.iter() {
        val name = *e.key;
        if (known.get(name) != null || starts_with(name, "_")) {
            continue;
        }
        put(&d.fns, this.c_fn(d, *e.value) ?? continue);
    }
}

// function c as the parser reads one; its types Volt has none for BAD
attach fn c_fn(this: checker&, d: cdecls&, c: clang::CXCursor) -> cfn? {
    val t = clang::clang_getCursorType(c);
    var out: cfn = { name: this.intern(cursor_name(c)), params: {}, ret: this.cx_ctype(clang::clang_getResultType(t), d, 0) ?? ctype::BAD, variadic: clang::clang_getCanonicalType(t).kind == clang::CXType_FunctionProto && clang::clang_isFunctionTypeVariadic(t) != 0 };
    out.stat = clang::clang_Cursor_getStorageClass(c) == clang::CX_SC_Static;
    val n = clang::clang_Cursor_getNumArguments(c);
    if (n < 0) {
        return null;
    }
    for (i) in 0..n {
        val a = clang::clang_Cursor_getArgument(c, @cast<u32>(i));
        val an = cursor_name(a);
        var name: str? = null;
        if (an.len() > 0) {
            name = this.intern(copy an);
        }
        put(&out.params, { name: name, ty: this.cx_ctype(clang::clang_getCursorType(a), d, 0) ?? ctype::BAD });
    }
    return out;
}

// struct s's members the parser couldn't read, by libclang's types for them, each where it is among
// the others
attach fn c_fill_struct(this: checker&, d: cdecls&, u: c_unit&, s: cstruct&) -> void {
    var name = s.tag;
    var rt: clang::CXType? = null;
    if (s.tag[0] != '#') {
        rt = clang::clang_getCursorType(*(u.records.get(name) ?? return));
    } else {
        rt = u.record_type(*(d.typedef_of.get(name) ?? return));
    }
    val old = copy s.fields ?? return;
    var at: std::map<str, usize> = {};
    for (i) in 0..old.len {
        at.put(old.at(i).name, i);
    }
    var out: std::vec<cfield_decl> = {};
    var next: usize = 0; // the first of old not yet in out
    for (c&) in children(clang::clang_getTypeDeclaration(rt ?? return)).items() {
        if (clang::clang_getCursorKind(*c) != clang::CXCursor_FieldDecl || clang::clang_Cursor_isBitField(*c) != 0) {
            continue;
        }
        val n = this.intern(cursor_name(*c));
        if (n.len == 0) {
            continue;
        }
        val i = at.get(n);
        if (i) {
            while (next <= *i) {
                if (old.at(next).name.len > 0 || old.at(next).placeholder) {
                    put(&out, copy *old.at(next));
                }
                next += 1;
            }
            if (!has_bad(&old.at(*i).ty) || out.len == 0) {
                continue;
            }
            out.pop();
        }
        // (one Volt has no type for stays a nameless BAD one: the layout is partial)
        val t = this.cx_ctype(clang::clang_getCursorType(*c), d, 0);
        if (t) {
            put(&out, { name: n, ty: copy t });
        } else {
            put(&out, { name: "", ty: ctype::BAD });
        }
    }
    while (next < old.len) {
        if (old.at(next).name.len > 0 || old.at(next).placeholder) {
            put(&out, copy *old.at(next));
        }
        next += 1;
    }
    s.fields = move out;
}
