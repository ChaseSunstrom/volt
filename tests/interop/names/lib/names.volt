// names: a package whose types, methods, fields and comments are named like what other languages
// keep, or have already (tests/interop.rs, bindings_names): its bindings have to compile in each
use std::string;

// types named like keywords
public enum lambda: u8 { off, on, init, constructor, context }
// (values that need all the tag's bits, and none that is 0)
public enum level: i64 { low = -5, high = 9000000000 }
public enum huge: u64 { one = 1, most = 18446744073709551615 }
public enum least: i64 { min = -9223372036854775808, max = 9223372036854775807 }
public enum small: i8 { below = -1, above }
public enum mode: i32 { read, write }
public struct event { at: i64; kind: lambda; }
public struct range { lo: i32; hi: i32; }
public struct record { name: str; id: u32; }
public struct union_ { x: i32; }
public struct closed { x: i32; }
public struct package { size: u64; }
public struct interface { n: i32; }
public struct function { n: i32; }
public struct end { n: i32; }
public struct def { n: i32; }
public struct map { n: i32; }
public struct box { n: i32; }
public struct text { n: i32; }
// and like types the bindings use themselves
public struct Array { n: i32; }
public struct List { n: i32; }
public struct Error { n: i32; }
public struct Result { n: i32; }
public struct Option { n: i32; }
public struct Vec { n: i32; }
public struct Pointer { n: i32; }
public struct String { n: i32; }
public struct Int { n: i32; }
public struct Long { n: i32; }
public error Exception { lost, None, init, self, name, test, Unknown }
// and like macros of C's headers, on one system or another
public enum constant: i32 { HUGE = 1, NAN, INFINITY, OVERFLOW, DOMAIN, EOF, NULL, SEEK_SET, ENOENT, SIGINT, M_PI, stdin, errno, unix, linux, WIN32, major, minor }
public error Domain { DOMAIN, EDOM, HUGE, isnan }
public struct stdout { errno: i32; HUGE: i32; major: i32; INT_MAX: i32; }
// and like the locals and members of the code generated (each goes through names_X and names_X_each)
public struct user { n: i32; }
public struct err { n: i32; }
public struct value { n: i32; }
public struct ptr { n: i32; }
public struct code { n: i32; }
public struct call { n: i32; }
public struct r { n: i32; }
public struct result { name: str; n: i32; }
public struct arena { name: str; n: i32; }
public enum e: i32 { none, some }
export struct owner { n: i32; }
// and like the package
export struct names { n: i32; }
// a field named like its struct, or like another
public struct size { size: u64; range: range; }

public trait object {
    fn type(this, x: i32) -> i32;
    fn size(this) -> u64;
}

struct seven {
    n: i32;
}

attach object -> seven {
    fn type(this, x: i32) -> i32 {
        return x + this.n;
    }
    fn size(this) -> u64 {
        return 7;
    }
}

// an export struct, with the methods a class has in one language or another
export struct session { text: std::string; count: i32; }
export struct token { n: i32; }
export struct client { name: std::string; }

// how many of the sessions made aren't freed
var live_count: i32 = 0;
attach fn delete(this: session&) -> void { live_count -= 1; }
export fn names_live() -> i32 { return live_count; }

export fn session_new(text: str) -> session {
    live_count += 1;
    return { text: std::string::from(text), count: 0 };
}
// (a method of a type's name, giving that type)
export fn session_token(s: session&) -> token { return { n: s.count }; }
export fn session_client(s: session&) -> client { return { name: copy s.text }; }
export fn client_session(c: client&) -> session { return session_new(c.name.as_str()); }
export fn session_from(n: i32) -> session {
    live_count += 1;
    return { text: std::string::from("from"), count: n };
}
export fn session_close(s: session&) -> i32 { s.count += 1; return s.count; }
export fn session_session(s: session&) -> i32 { return s.count + 1; }
export fn session_wait(s: session&) -> i32 { return s.count + 2; }
export fn session_in(s: session&, x: i32) -> bool { return s.count == x; }
export fn session_self(s: session&) -> i32 { return s.count + 3; }
export fn session_toString(s: session&) -> str { return s.text.as_str(); }
export fn session_hashCode(s: session&) -> i32 { return 7; }
export fn session_equals(s: session&, o: session&) -> bool { return s.count == o.count; }
export fn session_finalize(s: session&) -> i32 { return s.count + 4; }
export fn session_dispose(s: session&) -> i32 { return s.count + 5; }
export fn session_constructor(s: session&) -> i32 { return s.count + 7; }
export fn session_runtimeType(s: session&) -> i32 { return s.count + 8; }
export fn session_getClass(s: session&) -> i32 { return s.count + 9; }
export fn session_init(s: session&) -> i32 { return s.count + 10; }
export fn session_deinit(s: session&) -> i32 { return s.count + 11; }
export fn session_drop(s: session&) -> i32 { return s.count + 12; }
export fn session_release(s: session&) -> i32 { return s.count + 13; }
export fn session_handle(s: session&) -> i32 { return s.count + 14; }
export fn session_from_raw(s: session&) -> i32 { return s.count + 15; }
export fn session_get(s: session&) -> i32 { return s.count + 16; }
export fn session_errno(s: session&) -> i32 { return s.count + 17; }
export fn session_major(s: session&) -> i32 { return s.count + 18; }

// (a method beside one that has the name it gets, and methods named like Python's types)
export fn client_close(c: client&) -> i32 { return 1; }
export fn client_close_(c: client&) -> i32 { return 2; }
export fn client_from(c: client&) -> i32 { return 3; }
export fn client_from_(c: client&) -> i32 { return 4; }
export fn client_int(c: client&, x: i32) -> i32 { return x; }
export fn client_str(c: client&, x: str) -> std::string { return std::string::from(x); }

// a comment that ends one, or starts one: */ /* and "quotes" """three""" 'one' \u0041 \users {@code}
// <b> & ${x} #{y} %d ]] --[[ on two lines, naïve
export fn names_event(e: event) -> event { return e; }
export fn names_range(r: range) -> i32 { return r.hi - r.lo; }
export fn names_ranges(rs: range[..]) -> i32 {
    var t = 0;
    for (r) in rs {
        t += r.hi - r.lo;
    }
    return t;
}
export fn names_record(r: record) -> u32 { return r.id + @cast<u32>(r.name.len); }
export fn names_lambda(x: lambda?) -> lambda? { return x; }
export fn names_closed(x: closed) -> closed { return x; }
export fn names_union(x: union_) -> union_ { return x; }
export fn names_package(x: package) -> package { return x; }
export fn names_interface(x: interface) -> interface { return x; }
export fn names_function(x: function) -> function { return x; }
export fn names_end(x: end) -> end { return x; }
export fn names_def(x: def) -> def { return x; }
export fn names_map(x: map) -> map { return x; }
export fn names_box(x: box) -> box { return x; }
export fn names_text(x: text) -> text { return x; }
export fn names_Array(x: Array) -> Array { return x; }
export fn names_List(x: List) -> List { return x; }
export fn names_Error(x: Error) -> Error { return x; }
export fn names_Result(x: Result) -> Result { return x; }
export fn names_Option(x: Option) -> Option { return x; }
export fn names_Vec(x: Vec) -> Vec { return x; }
export fn names_Pointer(x: Pointer) -> Pointer { return x; }
export fn names_String(x: String) -> String { return x; }
export fn names_Int(x: Int) -> Int { return x; }
export fn names_Long(x: Long) -> Long { return x; }
export fn names_size(x: size) -> size { return x; }
export fn names_object(o: object&) -> i32 { return o.type(1) + @cast<i32>(o.size()); }
export fn names_seven() -> object {
    val s: seven = { n: 7 };
    var o: object = move s;
    return move o;
}
export fn names_fail(x: i32) -> Exception!i32 {
    if (x == 0) {
        return Exception::lost;
    }
    if (x == 1) {
        return Exception::None;
    }
    return x;
}
export fn names_level(x: level, m: mode) -> level {
    if (m == mode::write) {
        return level::high;
    }
    return x;
}
export fn names_small(x: small) -> small { return x; }
export fn names_huge(x: huge?) -> huge? { return x; }
export fn names_least(x: least) -> least { return x; }
export fn names_constant(NAN: constant, major: i32) -> Domain!constant {
    if (major == 0) {
        return Domain::HUGE;
    }
    return NAN;
}
export fn names_stdout(x: stdout) -> stdout { return x; }
export fn names_say(x: str) -> std::string { return std::string::from(x); }
export fn names_list(xs: i32[..]) -> std::vec<i32> {
    var v: std::vec<i32> = {};
    for (x) in xs {
        v.push(x) catch @panic("out of memory");
    }
    return v;
}
export fn names_each(f: fn(event, str) -> lambda) -> lambda { return f({ at: 1, kind: lambda::on }, "é"); }
// optionals: one before a parameter that isn't, and structs with text and without
export fn names_first(a: i32?, b: i32, c: i32?, d: bool?) -> i32 { return (a ?? 0) + b + (c ?? 0); }
export fn names_maybe(r: record?, e: event?) -> record? {
    if (e != null) {
        return null;
    }
    return r;
}
export fn names_maybes(rs: record?[..], es: event?[..]) -> usize { return rs.len + es.len; }

export fn names_user(x: user, xs: user[..], y: user?) -> user? { return y ?? x; }
export fn names_user_each(f: fn(user) -> user, x: user) -> Exception!user { return f(x); }
export fn names_err(x: err, xs: err[..], y: err?) -> err? { return y ?? x; }
export fn names_err_each(f: fn(err) -> err, x: err) -> Exception!err { return f(x); }
export fn names_value(x: value, xs: value[..], y: value?) -> value? { return y ?? x; }
export fn names_value_each(f: fn(value) -> value, x: value) -> Exception!value { return f(x); }
export fn names_ptr(x: ptr, xs: ptr[..], y: ptr?) -> ptr? { return y ?? x; }
export fn names_ptr_each(f: fn(ptr) -> ptr, x: ptr) -> Exception!ptr { return f(x); }
export fn names_code(x: code, xs: code[..], y: code?) -> code? { return y ?? x; }
export fn names_code_each(f: fn(code) -> code, x: code) -> Exception!code { return f(x); }
export fn names_call(x: call, xs: call[..], y: call?) -> call? { return y ?? x; }
export fn names_call_each(f: fn(call) -> call, x: call) -> Exception!call { return f(x); }
export fn names_r(x: r, xs: r[..], y: r?) -> r? { return y ?? x; }
export fn names_r_each(f: fn(r) -> r, x: r) -> Exception!r { return f(x); }
export fn names_result(x: result, xs: result[..], y: result?) -> result? { return y ?? x; }
export fn names_result_each(f: fn(result) -> result, x: result) -> Exception!result { return f(x); }
export fn names_arena(x: arena, xs: arena[..], y: arena?) -> arena? { return y ?? x; }
export fn names_arena_each(f: fn(arena) -> arena, x: arena) -> Exception!arena { return f(x); }
export fn names_e(x: e, xs: e[..], y: e?) -> e? { return y ?? x; }
export fn names_e_each(f: fn(e) -> e, x: e) -> Exception!e { return f(x); }
export fn owner_new(n: i32) -> owner { return { n: n }; }
export fn owner_same(o: owner&, x: owner&) -> bool { return o.n == x.n; }
export fn owner_maybe(o: owner&) -> owner? { return { n: o.n }; }
export fn owner_each(o: owner&, f: fn(owner&) -> i32) -> i32 { return f(o); }
export fn itself_new(n: i32) -> names { return { n: n }; }
export fn itself_maybe(x: names&) -> names? { return { n: x.n }; }
export fn itself_all(x: names&) -> std::vec<names> {
    var all: std::vec<names> = {};
    all.push({ n: x.n }) catch |e| @panic("out of memory");
    return all;
}
// two types with a method of one name
export attach fn finish(this: owner&) -> i32 { return this.n; }
export attach fn finish(this: names&) -> i32 { return this.n + 1; }

// parameters and types of one name, and functions named like what the wrappers call
export fn names_params(range: range, event: event, size: size, lambda: lambda, record: record, session: session&) -> range {
    if (lambda == lambda::on && record.id == 1 && session.count == 0 && event.at == 0) {
        return size.range;
    }
    return range;
}
export fn len(x: str) -> usize { return x.len; }
export fn print(x: i32) -> i32 { return x + 1; }
export fn enumerate(x: i32) -> i32 { return x + 2; }
export fn minor(x: i32) -> i32 { return x + 3; }
