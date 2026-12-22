// use zig { "file.zig" } as NAME; — an ordinary Zig file, called from Volt. bolt reads its public
// declarations (pub fns; pub const T = struct/enum { ... } with their fields and pub fns; pub consts
// of literals; structs without fields and pub const x = @import("x.zig") as namespaces), writes a
// shim file that imports it as a module and exports a C function for each, builds it with
// zig build-lib, and writes the Volt side (glue.rs). Nothing in the Zig code changes.
//
//   []const u8 -> str in, std::string out ([]u8 out too); []const T, []T -> T[..] in, std::vec<T>
//   out; ?T -> T?; E!T -> zig_error!T (the error's name); *T, *const T of a struct -> T&
//   a std.mem.Allocator parameter -> none in Volt: the shim passes Volt's allocator (the program's
//   std::mem::default_allocator, as a std.mem.Allocator: the shim's own memory comes from it too, so
//   no C library malloc is needed), and a slice such a function returns is the program's to free
//   (others are copied)
//   comptime T: type, x: anytype, comptime n: usize -> a generic Volt fn (<T: type>, <T_x: type>,
//   <n: usize>; @TypeOf(x) is T_x); fn Name(comptime T: type) type { return struct {..}; } -> a
//   generic Volt struct. Zig builds an instance per one a program uses (voltc asks for them)
//   a struct whose fields are all plain -> a Volt struct, by value; any other struct -> an owned
//   handle (made with Volt's allocator; delete calls its deinit, when it has one, and frees it; a
//   field f is f() and, a number, set_f(v))
//   an enum -> a Volt enum with the same values; a packed struct as any struct (u3 fields in a u8)
//   a union -> an owned handle with a maker per field (U::f(v)); union(enum)'s tag() and as_f()
//   reads, a bare union's f() reads and set_f(v)
//   an opaque type -> a handle Volt borrows from pointers to it (never freed by Volt)
//   pub const T = other.T, pub const f = @import("x.zig").f (a type, fn, const or namespace another
//   container has, public there or not) -> that one, under this name; a type inside a type ->
//   Outer_Inner
//   an extern fn of C's calling convention -> Volt's extern "C" fn when its types are numbers, else
//   through the shim when they're pointers to opaque types or extern structs, or its convention is
//   a platform's (Zig's own and uncallable ones are left out)
use super::glue::{base, blame, ident, key_of, number, prim, substitute, volt_ty, FnPass, Gen, Kind, Lang, Model, Recv, ShimOut, ShimParam, Sig, Ty, TypeDef, TypeInfo};
use super::{arg_path, fresh, save, stamp, Made, Req};
use crate::foreign::{int_value, lex, toks_line, Cur, Tok};
use std::cell::RefCell;
use std::collections::{BTreeMap, BTreeSet};
use std::fmt::Write;
use std::path::{Path, PathBuf};
use std::process::Command;

pub fn import(r: &Req) -> Result<(), String> {
    let [file] = r.args.as_slice() else {
        return Err(format!("use zig {{ \"file.zig\" }} as {}: name one Zig file", r.alias));
    };
    let file = arg_path(r, file);
    if !file.is_file() {
        return Err(format!("use zig: there's no {}", file.display()));
    }
    // the file and what it imports: any .zig file next to it or below
    let mut files = Vec::new();
    if let Some(d) = file.parent() {
        zig_files(d, &mut files);
    }
    // the file's own inputs (the instances zig rejected stay rejected until these change)
    let own_st = stamp(&files, "zig");
    // the instances of its generics a program asked for (voltc writes them)
    if r.out.join("instances").is_file() {
        files.push(r.out.join("instances"));
    }
    let st = stamp(&files, &format!("zig {} {} release={}", r.alias, file.display(), r.release));
    if fresh(r, &st) {
        return Ok(());
    }

    let mut w = Walker::default();
    w.file(&file);
    let model = w.model();
    let shim_file = r.out.join("shim.zig");
    let lib_file = r.out.join(format!("libvolt_import_{}.a", r.alias));
    let zig = std::env::var("ZIG").unwrap_or_else(|_| "zig".into());
    super::runs("zig", &zig, "version", "install Zig, or set $ZIG to the zig to use")?;
    let mode = if r.release { "ReleaseSafe" } else { "Debug" };
    // the shim with these instances, built: its Volt side, or zig's errors
    let barred = RefCell::default();
    let build = |lines: &[String], skip: &BTreeMap<String, String>| super::build_glue(&barred, lines, |lines, barred| {
        let mut m = model.clone();
        m.barred = barred.clone();
        let mut deinit = w.deinit.clone();
        instances(&mut m, &mut deinit, lines, &r.alias, skip);
        // a tagged union's payloads with a deinit (or optionals of one): its drop calls the active one's
        let unions = w.unions.iter().filter(|u| u.1 .0).map(|(u, (_, fs))| (u.clone(), (fs.len(), fs.iter().filter_map(|(f, t)| match t {
            Some(Ty::Named(n)) => deinit.get(n).map(|a| (f.clone(), *a, false)),
            Some(Ty::Opt(x)) => if let Ty::Named(n) = &**x { deinit.get(n).map(|a| (f.clone(), *a, true)) } else { None },
            _ => None,
        }).collect()))).collect();
        let lent = |t: &Option<Ty>| matches!(t, Some(Ty::Str | Ty::String | Ty::Slice(..) | Ty::Ref(..))) || matches!(t, Some(Ty::Opt(x)) if matches!(**x, Ty::Str | Ty::String | Ty::Slice(..) | Ty::Ref(..)));
        let tracked = w.unions.iter().filter(|(_, (tagged, fs))| !tagged || fs.iter().any(|(_, t)| lent(t))).map(|(u, _)| u.clone()).collect();
        let lang = Zig { deinit, opaques: w.opaques.clone(), unions, tracked };
        let (shim, volt, parts) = Gen::new(&m, &r.alias, &lang).write("the file");
        crate::build::write_if_changed(&shim_file, &shim)?;
        let mut c = Command::new(&zig);
        c.args(["build-lib", "-fPIC", "-fcompiler-rt", "-freference-trace", "-lc", "-O", mode, "--dep", "user"]).arg(format!("-Mroot={}", shim_file.display())).arg(format!("-Muser={}", file.display())).arg(format!("-femit-bin={}", lib_file.display()));
        c.arg("--cache-dir").arg(r.out.join("zig-cache"));
        let o = c.output().map_err(|e| format!("can't run {zig}: {e} (set $ZIG to the zig to use)"))?;
        let err = String::from_utf8_lossy(&o.stderr).into_owned();
        if o.status.success() { Ok((volt, err)) } else { Err(super::Rejected { parts: blame(&parts, &shim_file, &err), errors: err }) }
    });
    let methods = |l: &str, skip: &BTreeMap<String, String>| -> Vec<String> {
        let mut probe = model.clone();
        let made = instances(&mut probe, &mut w.deinit.clone(), std::slice::from_ref(&l.to_string()), &r.alias, skip);
        made.first().cloned().flatten().and_then(|t| probe.methods.get(&t).cloned()).unwrap_or_default().into_iter().map(|s| s.name).collect()
    };
    let (volt, _) = super::with_instances(r, &own_st, build, methods, |e| format!("use zig: zig couldn't build the glue for {}:\n{e}", file.display()))?;
    save(r, &Made { volt, flags: vec![lib_file.display().to_string()], deps: files }, &st)
}

fn zig_files(dir: &Path, out: &mut Vec<PathBuf>) {
    let Ok(rd) = std::fs::read_dir(dir) else { return };
    let mut paths: Vec<_> = rd.filter_map(|e| e.ok().map(|e| e.path())).collect();
    paths.sort();
    for p in paths {
        let name = p.file_name().map(|n| n.to_string_lossy().to_string()).unwrap_or_default();
        if p.is_dir() && !name.starts_with('.') && name != "zig-cache" && name != ".zig-cache" && name != "zig-out" {
            zig_files(&p, out);
        } else if p.extension().is_some_and(|x| x == "zig") {
            out.push(p);
        }
    }
}

// ---------- the file's public API ----------

#[derive(Default)]
struct Walker {
    m: Model,
    /// types with a deinit method, and whether it takes an allocator
    deinit: std::collections::BTreeMap<String, bool>,
    /// methods (type, name) that take self by value and may end it: they, or a fn they lead to, free
    /// something, or do what can't be told (see ends_it)
    ends: BTreeSet<(String, String)>,
    /// every fn with a body in the file and those it imports, at any depth, by name: its file's id,
    /// its head and its body
    bodies: BTreeMap<String, Vec<Body>>,
    /// what ends_it found of each fn it read
    judged: BTreeMap<String, bool>,
    /// what each container (a file, a type's body) declares, by its id, read when it's first asked
    /// for: where a name in a signature leads
    scopes: RefCell<BTreeMap<String, Scope>>,
    /// the model's name of each type Volt gets, by its container's id
    keys: BTreeMap<String, String>,
    /// the namespaces walked (by their ids)
    seen: BTreeSet<String>,
    /// opaque types and extern structs, by name
    opaques: BTreeSet<String>,
    extern_structs: BTreeSet<String>,
    /// extern fns a call can use: module, the type they're declared in, signature, and whether
    /// the convention is C's (else a platform's, called through the shim)
    externs: Vec<(Vec<String>, Option<String>, Sig, bool)>,
    /// unions: whether each is tagged, and its fields (payloads)
    unions: BTreeMap<String, (bool, Vec<(String, Option<Ty>)>)>,
}

/// a fn: the container it's read in (its names lead from there), its head and its body
type Body = (String, Vec<Tok>, Vec<Tok>);

/// a container's declarations: a file's, or a struct's, enum's, union's or opaque's
struct Scope {
    /// the container it's in ("": a file's)
    up: String,
    dir: PathBuf,
    /// the words before its body ([extern] struct, union(enum)); none for a file
    head: Vec<Tok>,
    body: Vec<Tok>,
    consts: BTreeMap<String, (Vec<Tok>, Vec<Tok>)>,
    fns: BTreeMap<String, (Vec<Tok>, Option<Vec<Tok>>)>,
    /// a type (it has fields, or is an enum, a union or opaque), not a namespace
    is_type: bool,
}

/// what a name leads to: a type or a namespace by its container's id, a fn, or a const of some
/// other value, by the container that declares it
enum Found {
    Type(String),
    Space(String),
    Fn(String, String),
    Val(String, String),
}

/// one declaration of a container (a field is read elsewhere: fields_in)
enum Item<'a> {
    /// quals: what's between pub and fn (export, extern "c")
    Fn { public: bool, quals: &'a [Tok], head: &'a [Tok], body: Option<&'a [Tok]> },
    Const { public: bool, is_var: bool, name: String, ty: &'a [Tok], value: &'a [Tok] },
}

/// how types are read where they're written: the type they're in (its name is Self), the type
/// parameters in scope, and where other names lead (none: a name is a type of that name)
#[derive(Clone, Copy, Default)]
struct Env<'a> {
    owner: Option<&'a str>,
    gens: &'a [String],
    find: Option<&'a dyn Fn(&[&str]) -> Option<Ty>>,
}

/// a type's place: its Volt name's module, the name and its path inside the module in Zig (Outer.Inner)
struct Owner {
    /// what the model calls it
    key: String,
    /// Zig's path of it in its module, where that isn't its name
    zig: String,
}

/// whether t is a dotted path (geo.Point), and its names
fn dotted(t: &[Tok]) -> Option<Vec<String>> {
    if t.is_empty() || t.len() % 2 == 0 {
        return None;
    }
    let names: Vec<String> = t.iter().step_by(2).filter_map(|x| if let Tok::Id(n) = x { Some(n.clone()) } else { None }).collect();
    (names.len() == t.len() / 2 + 1 && t.iter().skip(1).step_by(2).all(|x| *x == Tok::P(".".into()))).then_some(names)
}

/// a container's body in a const's value: the words before it, and it
fn container_of(value: &[Tok]) -> Option<(&[Tok], &[Tok])> {
    let o = value.iter().position(|x| *x == Tok::P("{".into()))?;
    let head = &value[..o];
    if !head.iter().any(|x| matches!(x, Tok::Id(w) if ["struct", "enum", "union", "opaque"].contains(&w.as_str()))) || !matches!(head.first(), Some(Tok::Id(w)) if ["extern", "packed", "struct", "enum", "union", "opaque"].contains(&w.as_str())) {
        return None;
    }
    let mut c = Cur { t: value, i: o };
    c.skip_group();
    // (anything after it: a value of the type, struct { .. }{ .. }, not the type)
    (c.i == value.len()).then(|| (head, &value[o + 1..c.i - 1]))
}

/// a container's declarations, in order
fn items(t: &[Tok]) -> Vec<Item<'_>> {
    let mut out = Vec::new();
    let mut c = Cur { t, i: 0 };
    while c.i < t.len() {
        let start = c.i;
        let public = c.eat("pub");
        // past qualifiers
        let q = c.i;
        while c.is_id("export") || c.is_id("inline") || c.is_id("noinline") || c.is_id("extern") || matches!(c.peek(), Some(Tok::Str(_))) {
            c.i += 1;
        }
        let quals = &t[q..c.i];
        if c.is_id("fn") {
            let s = c.i;
            // the signature up to its body (an error{...} set in it isn't the body)
            while c.i < t.len() && !c.is(";") {
                if c.is("(") || (c.is("{") && c.i > 0 && (t[c.i - 1] == Tok::Id("error".into()) || t[c.i - 1] == Tok::Id("struct".into()))) {
                    c.skip_group();
                    continue;
                }
                if c.is("{") {
                    break;
                }
                c.i += 1;
            }
            let head = &t[s..c.i];
            let at = c.i;
            let body = if c.is("{") {
                c.skip_group();
                Some(&t[at + 1..(c.i - 1).max(at + 1)])
            } else {
                c.i += 1;
                None
            };
            out.push(Item::Fn { public, quals, head, body });
            continue;
        }
        if c.is_id("const") || c.is_id("var") {
            let is_var = c.is_id("var");
            c.i += 1;
            let Some(name) = c.id() else {
                skip_decl(&mut c);
                continue;
            };
            let ts = c.i;
            while c.i < t.len() && !c.is("=") && !c.is(";") {
                c.i += 1;
            }
            let ty = if c.i > ts && t[ts] == Tok::P(":".into()) { &t[ts + 1..c.i] } else { &t[ts..ts] };
            if !c.eat("=") {
                skip_decl(&mut c);
                continue;
            }
            let vs = c.i;
            skip_decl(&mut c);
            out.push(Item::Const { public, is_var, name, ty, value: &t[vs..c.i.saturating_sub(1).max(vs)] });
            continue;
        }
        if c.is_id("test") || c.is_id("comptime") || c.is_id("usingnamespace") {
            skip_decl(&mut c);
            continue;
        }
        // a field (name: Type [= default],)
        if c.i == start {
            c.i += 1;
        }
        while c.i < t.len() && !c.is(",") && !c.is(";") {
            if c.is("(") || c.is("{") || c.is("[") {
                c.skip_group();
                continue;
            }
            c.i += 1;
        }
        c.i += 1;
    }
    out
}

/// t with the types it names (by their containers' ids) as the model calls them, or none when one
/// isn't public
fn renamed(t: &Ty, keys: &BTreeMap<String, String>) -> Option<Ty> {
    let go = |t: &Ty| renamed(t, keys).map(Box::new);
    Some(match t {
        Ty::Named(n) => Ty::Named(keys.get(n)?.clone()),
        Ty::Opt(x) => Ty::Opt(go(x)?),
        Ty::Res(x) => Ty::Res(go(x)?),
        Ty::Vec(x) => Ty::Vec(go(x)?),
        Ty::Slice(x, m) => Ty::Slice(go(x)?, *m),
        Ty::Ref(x, m) => Ty::Ref(go(x)?, *m),
        Ty::Ptr(x, m) => Ty::Ptr(go(x)?, *m),
        Ty::Array(x, n) => Ty::Array(go(x)?, *n),
        Ty::Map(k, v) => Ty::Map(go(k)?, go(v)?),
        Ty::Tuple(es) => Ty::Tuple(es.iter().map(|(n, e)| renamed(e, keys).map(|e| (n.clone(), e))).collect::<Option<_>>()?),
        x => x.clone(),
    })
}

impl Walker {
    /// container `id`'s declarations, read from its tokens
    fn open(&self, id: &str, up: &str, dir: &Path, head: &[Tok], body: &[Tok]) {
        if self.scopes.borrow().contains_key(id) {
            return;
        }
        let kind = |w: &str| head.iter().any(|x| *x == Tok::Id(w.into()));
        let mut s = Scope { up: up.to_string(), dir: dir.to_path_buf(), head: head.to_vec(), body: body.to_vec(), consts: BTreeMap::new(), fns: BTreeMap::new(), is_type: kind("enum") || kind("union") || kind("opaque") || !fields_in(body, Env::default(), false).is_empty() };
        for it in items(body) {
            match it {
                Item::Fn { head, body, .. } => {
                    if let Some(Tok::Id(n)) = head.get(1) {
                        s.fns.insert(n.clone(), (head.to_vec(), body.map(<[Tok]>::to_vec)));
                    }
                }
                Item::Const { name, ty, value, is_var: false, .. } => {
                    s.consts.insert(name, (ty.to_vec(), value.to_vec()));
                }
                Item::Const { .. } => {}
            }
        }
        self.scopes.borrow_mut().insert(id.to_string(), s);
    }

    /// a file's id, its declarations read; none when there's no such file
    fn open_file(&self, path: &Path) -> Option<String> {
        let path = super::canonicalize(path).unwrap_or(path.to_path_buf());
        let id = path.display().to_string();
        if !self.scopes.borrow().contains_key(&id) {
            let text = std::fs::read_to_string(&path).ok()?;
            self.open(&id, "", path.parent().unwrap_or(Path::new(".")), &[], &lex(&text));
        }
        Some(id)
    }

    /// where a dotted name written in container `scope` leads: looked up there, then in the
    /// containers around it
    fn find(&self, scope: &str, segs: &[String], depth: usize) -> Option<Found> {
        let first = segs.first()?;
        let mut at = scope.to_string();
        while !at.is_empty() {
            let (has, up) = {
                let all = self.scopes.borrow();
                let s = all.get(&at)?;
                (s.consts.contains_key(first) || s.fns.contains_key(first), s.up.clone())
            };
            if has {
                return self.member(&at, segs, depth);
            }
            at = up;
        }
        None
    }

    /// the same, its first name one of container `scope`'s own
    fn member(&self, scope: &str, segs: &[String], depth: usize) -> Option<Found> {
        // (a const naming itself, in a ring)
        if depth > 64 {
            return None;
        }
        let (name, rest) = segs.split_first()?;
        let (value, dir) = {
            let all = self.scopes.borrow();
            let s = all.get(scope)?;
            if s.fns.contains_key(name) {
                return rest.is_empty().then(|| Found::Fn(scope.to_string(), name.clone()));
            }
            (s.consts.get(name)?.1.clone(), s.dir.clone())
        };
        // the container itself, or what the rest of the path names in it
        let inside = |id: String, rest: &[String]| {
            if !rest.is_empty() {
                return self.member(&id, rest, depth + 1);
            }
            let is_type = self.scopes.borrow().get(&id)?.is_type;
            Some(if is_type { Found::Type(id) } else { Found::Space(id) })
        };
        match &value[..] {
            // @import("x.zig"), and .A.B after it
            [Tok::Id(i), Tok::P(o), Tok::Str(f), Tok::P(c), more @ ..] if i == "@import" && o == "(" && c == ")" && f.ends_with(".zig") => {
                let mut path = match more {
                    [] => Vec::new(),
                    [Tok::P(d), more @ ..] if d == "." => dotted(more)?,
                    _ => return None,
                };
                path.extend(rest.iter().cloned());
                return inside(self.open_file(&dir.join(f))?, &path);
            }
            [Tok::Id(t), Tok::P(o), Tok::P(c)] if t == "@This" && o == "(" && c == ")" => return inside(scope.to_string(), rest),
            _ => {}
        }
        if let Some((head, body)) = container_of(&value) {
            let id = format!("{scope}#{name}");
            self.open(&id, scope, &dir, head, body);
            return inside(id, rest);
        }
        if let Some(mut path) = dotted(&value) {
            path.extend(rest.iter().cloned());
            if let Some(f) = self.find(scope, &path, depth + 1) {
                return Some(f);
            }
        }
        rest.is_empty().then(|| Found::Val(scope.to_string(), name.clone()))
    }

    /// the type a dotted name in container `scope` leads to, by its container's id: Self for the
    /// type `own`, and a const naming a type Volt has (const Id = u32) that one
    fn named(&self, scope: &str, own: Option<&str>, segs: &[&str]) -> Option<Ty> {
        let segs: Vec<String> = segs.iter().map(|x| x.to_string()).collect();
        match self.find(scope, &segs, 0)? {
            Found::Type(id) if own == Some(id.as_str()) => Some(Ty::SelfTy),
            Found::Type(id) => Some(Ty::Named(id)),
            Found::Val(at, name) => {
                let value = self.scopes.borrow().get(&at)?.consts.get(&name)?.1.clone();
                // (its own name in it would come back here)
                if value.contains(&Tok::Id(name)) {
                    return None;
                }
                parse_ty(&value, Env { find: Some(&|n| self.named(&at, own, n)), ..Env::default() })
            }
            _ => None,
        }
    }

    /// the model, once the files are walked: its types under the names Volt gives them
    fn model(&mut self) -> Model {
        let keys = std::mem::take(&mut self.keys);
        let fix = |t: &mut Option<Ty>| *t = t.as_ref().and_then(|t| renamed(t, &keys));
        let sig = |s: &mut Sig| {
            s.params.iter_mut().for_each(|p| fix(&mut p.1));
            fix(&mut s.ret);
        };
        self.m.fns.iter_mut().for_each(|(_, s)| sig(s));
        self.m.methods.values_mut().flatten().for_each(&sig);
        self.m.fields.values_mut().flatten().for_each(&sig);
        self.externs.iter_mut().for_each(|(_, _, s, _)| sig(s));
        self.m.types.iter_mut().flat_map(|t| t.fields.iter_mut().flatten()).for_each(|f| fix(&mut f.2));
        self.unions.values_mut().flat_map(|u| u.1.iter_mut()).for_each(|f| fix(&mut f.1));
        self.m.aliases = std::mem::take(&mut self.m.aliases).into_iter().filter_map(|(m, n, t)| renamed(&t, &keys).map(|t| (m, n, t))).collect();
        self.keys = keys;
        let mut m = self.m.clone();
        for t in &mut m.types {
            // a type that frees what it holds can't be copied (or held by value) safely, nor can
            // an opaque one (Volt only ever borrows those)
            let has_deinit = self.deinit.contains_key(&t.name);
            let opaque = self.opaques.contains(&t.name);
            t.clone = !has_deinit && !t.is_enum && !opaque;
            t.opaque = has_deinit || opaque;
        }
        let frees = |t: &Option<Ty>| match t {
            Some(Ty::Opt(x)) => matches!(&**x, Ty::Named(n) if self.deinit.contains_key(n)),
            Some(Ty::Named(n)) => self.deinit.contains_key(n),
            _ => false,
        };
        // a tagged union holding a payload that frees what it holds: its drop frees that too, so it
        // can't be copied (and moves when passed by value)
        for t in &mut m.types {
            if self.unions.get(&t.name).is_some_and(|(_, ps)| ps.iter().any(|p| frees(&p.1))) {
                t.clone = false;
                t.opaque = true;
            }
        }
        // self by value is how Zig spells a method that only reads (fn len(self: List) usize), of a
        // type with a deinit too: such a one is lent its value. One that might end it or hand on
        // what it holds (it, or a fn it calls, may free something, it gives nothing back, or has
        // something that frees in or out) takes the value
        let owns: BTreeSet<String> = m.types.iter().filter(|t| t.opaque).map(|t| t.name.clone()).collect();
        for (u, ms) in &mut m.methods {
            for s in ms.iter_mut().filter(|s| s.recv == Recv::Value && owns.contains(u) && !self.ends.contains(&(u.clone(), s.name.clone()))) {
                if s.ret.as_ref().is_some_and(|r| reads(r, &owns)) && s.params.iter().flat_map(|p| &p.1).all(|t| !matches!(t, Ty::Ref(_, true)) && !holds(t, &owns)) {
                    s.recv = Recv::Ref;
                }
            }
        }
        // a union's reads copy its payload out: not one that frees what it holds (twice, then):
        // a tagged union's as_ read lends it instead; a bare union never knows which field to free,
        // so it isn't given one
        let uncopyable = |t: &Option<Ty>| {
            let t = match t {
                Some(Ty::Opt(x)) => Some(&**x),
                x => x.as_ref(),
            };
            matches!(t, Some(Ty::Ref(x, _)) if matches!(&**x, Ty::Named(n) if self.deinit.contains_key(n) || self.opaques.contains(n)))
        };
        for (u, ms) in &mut m.methods {
            let Some((tagged, _)) = self.unions.get(u) else { continue };
            for s in ms.iter_mut() {
                // a bare union's read of a payload with a deinit: lent too
                if !*tagged && s.recv == Recv::Ref && s.call.as_deref() == Some(&format!("=$r.{}", s.name)) && frees(&s.ret) {
                    let f = s.name.clone();
                    let (named, opt) = match s.ret.clone() {
                        Some(Ty::Opt(y)) => (*y, true),
                        Some(y) => (y, false),
                        None => continue,
                    };
                    let r = Ty::Ref(Box::new(named), true);
                    s.ret = Some(if opt { Ty::Opt(Box::new(r)) } else { r });
                    s.call = Some(if opt { format!("=if ($r.{f}) |*y| y else null") } else { format!("=&$r.{f}") });
                    s.src = format!("{u}.{f}, lent (reading a field that isn't the active one is a Zig safety check)");
                    continue;
                }
                let Some(f) = s.name.strip_prefix("as_").map(String::from) else { continue };
                // (the read gives an optional of the payload: Buf, or ?Buf)
                let payload_frees = matches!(&s.ret, Some(Ty::Opt(x)) if frees(&Some((**x).clone())));
                if *tagged && s.call.as_ref().is_some_and(|c| c.starts_with('=')) && payload_frees {
                    let Some(Ty::Opt(x)) = s.ret.clone() else { continue };
                    let (named, opt) = match *x {
                        Ty::Opt(y) => (*y, true),
                        y => (y, false),
                    };
                    s.ret = Some(Ty::Opt(Box::new(Ty::Ref(Box::new(named), true))));
                    s.call = Some(if opt { format!("=if ($r.* == .{f}) (if ($r.{f}) |*y| y else null) else null") } else { format!("=if ($r.* == .{f}) &$r.{f} else null") });
                    s.src = format!("{u}.{f}, lent, when it's the active field");
                }
            }
            ms.retain(|s| {
                let ours = s.call.as_ref().is_some_and(|c| c.starts_with('='));
                let why = if ours && s.params.first().is_some_and(|p| uncopyable(&p.1)) {
                    "its pointer payload is to a value Volt can't copy"
                } else if ours && frees(&s.ret) {
                    "it would copy a value that frees what it holds"
                } else {
                    return true;
                };
                m.left_out.push(format!("{u}::{} ({why})", s.name));
                false
            });
        }
        // extern fns: of numbers alone, declared as the C functions they are; with pointers to
        // opaque types or extern structs, through the shim
        let c_ty = |t: &Option<Ty>, ret: bool| match t {
            Some(Ty::Prim(_)) => true,
            Some(Ty::Unit) => ret,
            Some(Ty::Named(n)) => self.extern_structs.contains(n),
            Some(Ty::Ref(x, _)) => matches!(&**x, Ty::Named(n) if self.opaques.contains(n) || self.extern_structs.contains(n)),
            Some(Ty::Opt(x)) => matches!(&**x, Ty::Ref(x, _) if matches!(&**x, Ty::Named(n) if self.opaques.contains(n) || self.extern_structs.contains(n))),
            _ => false,
        };
        for (module, owner, s, c_cc) in &self.externs {
            if let Some(why) = s.skip {
                m.left_out.push(format!("{} (an extern fn with {why})", s.name));
            } else if !s.params.iter().all(|p| c_ty(&p.1, false)) {
                m.left_out.push(format!("{} (an extern fn with a parameter of a type C doesn't have)", s.name));
            } else if !c_ty(&s.ret, true) {
                m.left_out.push(format!("{} (an extern fn with a result of a type C doesn't have)", s.name));
            } else if *c_cc && owner.is_none() && super::volt_name(&s.name) == s.name && s.params.iter().all(|p| matches!(p.1, Some(Ty::Prim(_)))) {
                let ps: Vec<String> = s.params.iter().map(|(n, t)| format!("{}: {}", super::volt_name(n), if let Some(Ty::Prim(x)) = t { x } else { "" })).collect();
                let ret = if let Some(Ty::Prim(x)) = s.ret { x } else { "void" };
                m.externs.push((module.clone(), format!("// Zig: {}\nextern \"C\" fn {}({}) -> {ret};\n", s.src, s.name, ps.join(", "))));
            } else {
                match owner {
                    Some(o) => m.methods.entry(o.clone()).or_default().push(s.clone()),
                    None => m.fns.push((module.clone(), s.clone())),
                }
            }
        }
        m
    }

    fn file(&mut self, path: &Path) {
        let Some(id) = self.open_file(path) else { return };
        self.seen.insert(id.clone());
        self.read_bodies(&id);
        self.container(&id, &[], None, &[]);
    }

    /// container `scope`'s public declarations; `owner` is the type whose methods its fns are (its
    /// id is scope), `gens` the type parameters in scope (a generic type's)
    fn container(&mut self, scope: &str, module: &[String], owner: Option<&Owner>, gens: &[String]) {
        let Some(body) = self.scopes.borrow().get(scope).map(|s| s.body.clone()) else { return };
        for it in items(&body) {
            match it {
                Item::Fn { public: true, quals, head, body } => self.func(scope, module, owner, gens, None, quals, head, body),
                Item::Const { public: true, is_var, name, ty, value } => {
                    if is_var {
                        self.m.left_out.push(format!("var {name} (a fn that reads or sets it can be called)"));
                    } else {
                        self.decl(scope, &name, ty, value, module, owner, gens);
                    }
                }
                _ => {}
            }
        }
    }

    /// a pub fn of container `scope`, or of another it's named from (as `named`)
    #[allow(clippy::too_many_arguments)]
    fn func(&mut self, scope: &str, module: &[String], owner: Option<&Owner>, gens: &[String], named: Option<&str>, quals: &[Tok], head: &[Tok], body: Option<&[Tok]>) {
        let own = owner.map(|_| scope);
        if let (Some(b), None, Some(Tok::Id(x))) = (body, owner, head.last()) {
            // fn Name(comptime T: type) type { ... return struct { ... }; }: a generic type
            if x == "type" {
                self.type_fn(scope, named, head, b, module);
                return;
            }
        }
        let mut sig = sig_in(head, Env { owner: own.and_then(|o| o.rsplit('#').next()), gens, find: Some(&|n| self.named(scope, own, n)) });
        if let Some(n) = named {
            sig.name = n.to_string();
        }
        let name = sig.name.clone();
        if body.is_none() {
            // an extern fn: C's calling convention unless it says another (.name, or an
            // expression: a platform's, which the shim calls)
            let cc = head.iter().position(|x| *x == Tok::Id("callconv".into())).map(|i| &head[(i + 2).min(head.len())..]);
            let cc_name = cc.map(|r| match r {
                [Tok::P(d), Tok::Id(c), Tok::P(e), ..] if d == "." && e == ")" => c.trim_start_matches('@').trim_matches('"').to_string(),
                _ => String::new(),
            });
            let c_cc = cc_name.as_deref().is_none_or(|c| c == "c" || c == "C");
            // Zig's own can't be exported for the symbol to exist; these can't be called
            let uncallable = cc_name.as_deref().is_some_and(|c| matches!(c, "naked" | "Naked" | "inline" | "Inline" | "async" | "Async") || c.contains("interrupt") || c.contains("signal"));
            if !quals.contains(&Tok::Id("extern".into())) {
                self.m.left_out.push(format!("{name} (a declaration without a body{})", if quals.is_empty() { "" } else { ", defined elsewhere" }));
            } else if matches!(cc_name.as_deref(), Some("auto" | "Unspecified")) {
                self.m.left_out.push(format!("{name} (an extern fn with Zig's own calling convention: nothing can export one for it to link)"));
            } else if uncallable {
                self.m.left_out.push(format!("{name} (an extern fn with a calling convention a call can't use)"));
            } else {
                sig.src = format!("pub extern {}", toks_line(head));
                self.externs.push((module.to_vec(), owner.map(|o| o.key.clone()), sig, c_cc));
            }
            return;
        }
        match owner {
            Some(o) if name == "deinit" => {
                self.deinit.insert(o.key.clone(), sig.params.iter().any(|p| p.1 == Some(Ty::Alloc)));
            }
            Some(o) => {
                if let (Recv::Value, Some(b)) = (sig.recv, body) {
                    if self.ends_it(scope, head, b) {
                        self.ends.insert((o.key.clone(), name));
                    }
                }
                self.m.methods.entry(o.key.clone()).or_default().push(sig);
            }
            None => self.m.fns.push((module.to_vec(), sig)),
        }
    }

    /// the fns with a body of file `id` and of the files it imports
    fn read_bodies(&mut self, id: &str) {
        let (mut files, mut seen) = (vec![id.to_string()], BTreeSet::from([id.to_string()]));
        while let Some(id) = files.pop() {
            let Some((t, dir)) = self.scopes.borrow().get(&id).map(|s| (s.body.clone(), s.dir.clone())) else { continue };
            for (i, x) in t.iter().enumerate() {
                if *x == Tok::Id("fn".into()) {
                    if let Some(Item::Fn { head, body: Some(b), .. }) = items(&t[i..]).into_iter().next() {
                        if let Some(Tok::Id(n)) = head.get(1) {
                            self.bodies.entry(unquoted(n).to_string()).or_default().push((id.clone(), head.to_vec(), b.to_vec()));
                        }
                    }
                }
                if let [Tok::Id(w), Tok::P(_), Tok::Str(f), ..] = &t[i..] {
                    if w == "@import" && f.ends_with(".zig") {
                        files.extend(self.open_file(&dir.join(f)).filter(|f| seen.insert(f.clone())));
                    }
                }
            }
        }
    }

    /// May a fn of container `scope` that's given a value end what the value holds: free it, grow it
    /// (which frees the old memory) or keep it? True unless its body and those of all the fns it
    /// leads to only do what can't: a method lent a value it frees would free it twice, while one
    /// that takes a value it only reads costs its caller the value.
    fn ends_it(&mut self, scope: &str, head: &[Tok], body: &[Tok]) -> bool {
        let key = |(at, head, _): &Body| format!("{at} {}", toks_line(head));
        let first = (scope.to_string(), head.to_vec(), body.to_vec());
        let (mut todo, mut seen) = (vec![first.clone()], BTreeSet::from([key(&first)]));
        while let Some(f) = todo.pop() {
            let next = match self.judged.get(&key(&f)) {
                Some(false) => continue,
                Some(true) => None,
                None => self.leads_to(&f),
            };
            let Some(next) = next else {
                self.judged.extend([(key(&f), true), (key(&first), true)]);
                return true;
            };
            todo.extend(next.into_iter().filter(|f| seen.insert(key(f))));
        }
        self.judged.extend(seen.into_iter().map(|k| (k, false)));
        false
    }

    /// the fns a fn's body calls or names; none when it does something that may end a value itself
    fn leads_to(&self, (scope, head, body): &Body) -> Option<Vec<Body>> {
        let p = |i: usize, x: &str| matches!(body.get(i), Some(Tok::P(q)) if q == x);
        let word = |i: usize, ws: &[&str]| matches!(body.get(i), Some(Tok::Id(w)) if ws.contains(&w.as_str()));
        // the values in it whose container is known: its parameters, and locals that name one
        let mut known: BTreeMap<String, String> = BTreeMap::new();
        let mut locals: BTreeSet<&str> = BTreeSet::from(["_"]);
        // where their declarations' = are
        let mut declared: BTreeSet<usize> = BTreeSet::new();
        for t in (Cur { t: head, i: 2 }).group_items() {
            if let Some(colon) = t.iter().position(|x| *x == Tok::P(":".into())) {
                if let (Some(Tok::Id(n)), Some(id)) = (colon.checked_sub(1).map(|i| &t[i]), self.container_named(scope, &t[colon + 1..])) {
                    known.insert(n.clone(), id);
                }
            }
        }
        let mut out = Vec::new();
        let mut i = 0;
        while i < body.len() {
            // a call of a value: f(x)(y), fs[i](x), self.f.?(x), self.f.*(x)
            if p(i, "(") && i > 0 {
                let deref = i > 1 && (p(i - 1, "?") || p(i - 1, "*")) && p(i - 2, ".");
                let group = p(i - 1, ")") && !opened(body, i - 1).is_some_and(|o| o > 0 && word(o - 1, &["if", "while", "for", "switch", "align", "callconv"]));
                if deref || group || p(i - 1, "]") {
                    return None;
                }
            }
            // an assignment to something that isn't the fn's own
            if p(i, "=") && !declared.contains(&i) && !p(i + 1, "=") && !p(i + 1, ">") && i > 0 && !["=", "!", "<", ">", "+", "-", "*", "/", "%", "&", "|", "^"].iter().any(|x| p(i - 1, x) && !(*x == "*" && i > 1 && p(i - 2, "."))) {
                let mut s = i;
                while s > 0 && !["(", ")", "{", "}", ",", ";", "|", ":", "="].iter().any(|x| p(s - 1, x)) {
                    s = if p(s - 1, "]") { opened(body, s - 1)? } else { s - 1 };
                }
                if p(s, ">") || word(s, &["else"]) {
                    s += 1;
                }
                // (.name = v in a value, and name: T = v in a type)
                let field = s > 0 && (p(s - 1, ":") || p(s, ".") && (p(s - 1, "{") || p(s - 1, ",")));
                if !field && !matches!(body.get(s), Some(Tok::Id(n)) if locals.contains(n.as_str())) {
                    return None;
                }
            }
            let Some(Tok::Id(first)) = body.get(i) else {
                i += 1;
                continue;
            };
            if first == "asm" {
                return None;
            }
            if first == "fn" {
                // (a fn of a type made in here: its name isn't a call; its body is read on)
                i += 2;
                continue;
            }
            if matches!(first.as_str(), "const" | "var") {
                if let Some(Tok::Id(n)) = body.get(i + 1) {
                    locals.insert(n);
                    // const s = self; or self.inner;
                    let v = (i + 2..body.len()).find(|j| p(*j, "=") || p(*j, ";")).unwrap_or(body.len());
                    declared.insert(v);
                    let e = (v..body.len()).find(|j| p(*j, ";")).unwrap_or(body.len());
                    let value = body.get(v + 1..e).unwrap_or_default();
                    let value = match value {
                        [Tok::P(a), rest @ ..] if a == "&" => rest,
                        [rest @ .., Tok::P(d), Tok::P(s)] if d == "." && s == "*" => rest,
                        x => x,
                    };
                    if let Some(id) = dotted(value).and_then(|v| self.held_by(&known, &v)) {
                        known.insert(n.clone(), id);
                    }
                    i += 2;
                    continue;
                }
            }
            // a dotted name, and whether it's called
            let after = i > 0 && p(i - 1, ".");
            let mut segs = vec![first.clone()];
            i += 1;
            while p(i, ".") {
                let Some(Tok::Id(n)) = body.get(i + 1) else { break };
                segs.push(n.clone());
                i += 2;
            }
            let called = p(i, "(");
            let fn_of = |at: &str, n: &str| -> Option<Option<Body>> { self.scopes.borrow().get(at)?.fns.get(n).map(|(h, b)| b.clone().map(|b| (at.to_string(), h.clone(), b))) };
            let (last, path) = segs.split_last()?;
            // the fn itself, where that's known: self.f, Self.f, f, file.f
            let found = if after {
                None
            } else if let Some(at) = self.held_by(&known, path) {
                fn_of(&at, last)
            } else if let Some(Found::Fn(at, n)) = self.find(scope, &segs, 0) {
                fn_of(&at, &n)
            } else {
                None
            };
            if let Some(f) = found {
                // (an extern fn could do anything)
                out.push(f.filter(|_| last != "deinit")?);
                continue;
            }
            let keyword = path.is_empty() && !after && ["if", "while", "for", "switch", "and", "or", "return", "orelse", "catch", "try", "else", "defer", "errdefer", "align", "callconv", "enum", "union", "struct", "packed", "inline", "break", "comptime", "nosuspend", "linksection", "addrspace"].contains(&last.as_str());
            if !called || keyword {
                continue;
            }
            // Zig's own (@min(a, b)), but for the one that calls what it's given
            if last.starts_with('@') && !last.starts_with("@\"") {
                if last == "@call" {
                    return None;
                }
                continue;
            }
            let name = unquoted(last);
            let low = name.to_lowercase();
            if ["free", "deinit", "destroy", "close", "unmap", "realloc", "remap", "resize", "owned"].iter().any(|w| low.contains(w)) || ["append", "insert", "put", "ensure", "getOrPut", "push", "expand", "grow", "shrink", "replaceRange", "addOne", "addMany"].iter().any(|w| name.starts_with(w)) {
                return None;
            }
            if !after && !path.is_empty() && self.is_std(scope, first) {
                continue;
            }
            // a method of a value whose type isn't known: any fn here of that name, or else one of
            // std's that only read (or make something new)
            match self.bodies.get(name) {
                Some(fs) if !path.is_empty() || after => out.extend(fs.iter().cloned()),
                _ if STD_READS.contains(&name) && (!path.is_empty() || after) => {}
                _ => return None,
            }
        }
        Some(out)
    }

    /// the container of the type written as t in container `scope`, or of what it points at
    fn container_named(&self, scope: &str, t: &[Tok]) -> Option<String> {
        fn inner(t: Ty, scope: &str) -> Option<String> {
            match t {
                Ty::SelfTy => Some(scope.to_string()),
                Ty::Named(id) => Some(id),
                Ty::Opt(x) | Ty::Ref(x, _) | Ty::Ptr(x, _) => inner(*x, scope),
                _ => None,
            }
        }
        inner(parse_ty(t, Env { owner: scope.rsplit('#').next(), find: Some(&|n| self.named(scope, None, n)), ..Env::default() })?, scope)
    }

    /// the container of the value a dotted name leads to, from a value in `known` through fields
    fn held_by(&self, known: &BTreeMap<String, String>, path: &[String]) -> Option<String> {
        let (first, fields) = path.split_first()?;
        fields.iter().try_fold(known.get(first)?.clone(), |at, f| {
            let body = self.scopes.borrow().get(&at)?.body.clone();
            let mut c = Cur { t: &body, i: 0 };
            while c.i < body.len() {
                if matches!(&body[c.i..], [Tok::Id(n), Tok::P(o), ..] if n == f && o == ":") {
                    let s = c.i + 2;
                    let e = (s..body.len()).find(|i| matches!(&body[*i], Tok::P(x) if x == "," || x == "=")).unwrap_or(body.len());
                    return self.container_named(&at, &body[s..e]);
                }
                if c.is("{") || c.is("(") {
                    c.skip_group();
                    continue;
                }
                c.i += 1;
            }
            None
        })
    }

    /// does a name in container `scope` lead into Zig's std (const mem = std.mem)?
    fn is_std(&self, scope: &str, name: &str) -> bool {
        let (mut scope, mut name) = (scope.to_string(), name.to_string());
        for _ in 0..16 {
            let Some(Found::Val(at, n)) = self.find(&scope, &[name], 0) else { return false };
            let Some(value) = self.scopes.borrow().get(&at).and_then(|s| s.consts.get(&n).map(|c| c.1.clone())) else { return false };
            match &value[..] {
                [Tok::Id(i), Tok::P(_), Tok::Str(f), ..] if i == "@import" => return f == "std" || f == "builtin",
                [Tok::Id(n), ..] => (scope, name) = (at, n.clone()),
                _ => return false,
            }
        }
        false
    }

    /// pub const NAME [: T] = value, in container `scope`
    #[allow(clippy::too_many_arguments)]
    fn decl(&mut self, scope: &str, name: &str, ty: &[Tok], value: &[Tok], module: &[String], owner: Option<&Owner>, gens: &[String]) {
        // (error{..}: every error is its name)
        if matches!(value.first(), Some(Tok::Id(w)) if w == "error") {
            return;
        }
        match self.member(scope, &[name.to_string()], 0) {
            // const Self = @This()
            Some(Found::Type(id)) if owner.is_some() && id == scope => {}
            Some(Found::Type(_) | Found::Space(_)) if !gens.is_empty() => self.m.left_out.push(format!("{name} (a type inside a generic one)")),
            Some(Found::Type(id)) => match (self.keys.get(&id).cloned(), owner) {
                // one Volt has already: another name for it
                (Some(_), None) => self.m.aliases.push((module.to_vec(), name.to_string(), Ty::Named(id))),
                (Some(_), Some(o)) => self.m.aliases.push((module.to_vec(), format!("{}_{name}", base(&o.key)), Ty::Named(id))),
                (None, None) => self.typedef(&id, name, name, module),
                (None, Some(o)) => self.typedef(&id, &format!("{}_{name}", base(&o.key)), &format!("{}.{name}", o.zig), module),
            },
            Some(Found::Space(_)) if owner.is_some() => self.m.left_out.push(format!("{name} (a namespace inside a type)")),
            Some(Found::Space(id)) => {
                // (one another name reaches too: under the first)
                if self.seen.insert(id.clone()) {
                    let mut sub = module.to_vec();
                    sub.push(name.to_string());
                    self.container(&id, &sub, None, &[]);
                }
            }
            Some(Found::Fn(at, f)) => {
                // (a method of the type itself, under a second name, or another container's fn)
                let Some((head, body)) = self.scopes.borrow().get(&at).and_then(|s| s.fns.get(&f).cloned()) else { return };
                if body.is_none() {
                    self.m.left_out.push(format!("{name} (another name for the extern fn {f})"));
                } else if owner.is_none() || at == scope {
                    self.func(&at, module, owner, gens, Some(name), &[], &head, body.as_deref());
                } else {
                    self.m.left_out.push(format!("{name} (another container's fn, as a type's)"));
                }
            }
            found => {
                let (ty, value) = match found {
                    Some(Found::Val(at, n)) => self.scopes.borrow().get(&at).and_then(|s| s.consts.get(&n).cloned()).unwrap_or_default(),
                    _ => (ty.to_vec(), value.to_vec()),
                };
                self.constant(name, &ty, &value, module, owner);
            }
        }
    }

    /// the type whose container is `id`, as Volt's `name` (zig: its path in its module there)
    fn typedef(&mut self, id: &str, name: &str, zig: &str, module: &[String]) {
        let Some((head, b)) = self.scopes.borrow().get(id).map(|s| (s.head.clone(), s.body.clone())) else { return };
        let kw = |w: &str| head.iter().any(|x| *x == Tok::Id(w.into()));
        let key = self.key(module, name);
        let own = Owner { key: key.clone(), zig: zig.to_string() };
        let find = |w: &Self, segs: &[&str]| w.named(id, Some(id), segs);
        let def = TypeDef { module: module.to_vec(), name: key.clone(), generic: false, fields: None, variants: None, is_enum: false, clone: false, opaque: false, params: Vec::new(), rust_name: (zig != name).then(|| zig.to_string()) };
        self.keys.insert(id.to_string(), key.clone());
        if kw("opaque") {
            // known only by pointer: a borrowed handle, never freed by Volt
            self.opaques.insert(key);
            self.m.types.push(TypeDef { opaque: true, ..def });
        } else if kw("union") {
            let fields = fields_in(&b, Env { find: Some(&|n| find(self, n)), ..Env::default() }, true);
            if !self.union(id, def, &own, &head, fields) {
                self.keys.remove(id);
                return;
            }
        } else if kw("enum") {
            let mut c = Cur { t: &b, i: 0 };
            let mut vs = Vec::new();
            let mut next: i128 = 0;
            // the variants come first: names up to the first declaration
            while c.i < b.len() && !c.is_id("pub") && !c.is_id("fn") && !c.is_id("const") {
                let Some(n) = c.id() else { break };
                if c.eat("=") {
                    let s = c.i;
                    while c.i < b.len() && !c.is(",") {
                        c.i += 1;
                    }
                    let Some(x) = int_value(&b[s..c.i]) else {
                        self.m.left_out.push(format!("{name} (an enum whose {n} has a value bolt can't work out)"));
                        self.keys.remove(id);
                        return;
                    };
                    next = x;
                }
                // (_: other values may come, which have no name)
                if n != "_" {
                    vs.push((n, next));
                }
                next = next.wrapping_add(1);
                if !c.eat(",") {
                    break;
                }
            }
            self.m.types.push(TypeDef { variants: Some(vs), is_enum: true, clone: true, ..def });
        } else {
            let fields = fields_in(&b, Env { find: Some(&|n| find(self, n)), ..Env::default() }, false);
            if kw("extern") {
                self.extern_structs.insert(key.clone());
            }
            self.m.fields.insert(key, fields.iter().flat_map(|(f, _, t)| field_fns(name, f, t.as_ref())).collect());
            self.m.types.push(TypeDef { fields: Some(fields), ..def });
        }
        self.container(id, module, Some(&own), &[]);
    }

    /// what the model calls module's type `name` (its path, when another has the name)
    fn key(&self, module: &[String], name: &str) -> String {
        key_of(module, name, |n| self.m.types.iter().any(|t| t.name == n))
    }

    /// a const that isn't a type or a namespace: a literal is a val (Outer_NAME, a type's)
    fn constant(&mut self, name: &str, ty: &[Tok], value: &[Tok], module: &[String], owner: Option<&Owner>) {
        // a literal: an integer, a float, a bool or a string
        let t = parse_ty(ty, Env::default());
        let lit = match (t, value) {
            (Some(Ty::Prim(x)), v) if x != "bool" && number(v).is_some_and(|n| x.starts_with('f') || !n.1) => Some((x.to_string(), number(v).unwrap().0)),
            (None, v) if ty.is_empty() && number(v).is_some() => {
                let (n, float) = number(v).unwrap();
                Some((if float { "f64" } else { "i64" }.to_string(), n))
            }
            (Some(Ty::Prim("bool")) | None, [Tok::Id(b)]) if b == "true" || b == "false" => Some(("bool".into(), b.clone())),
            (Some(Ty::Str) | None, [Tok::Str(s)]) => Some(("str".into(), format!("\"{s}\""))),
            _ => None,
        };
        let name = owner.map_or(name.to_string(), |o| format!("{}_{name}", base(&o.key)));
        match lit {
            Some((ty, lit)) => self.m.consts.push((module.to_vec(), name, ty, lit)),
            None => self.m.left_out.push(format!("const {name} (its value isn't a number, bool or string)")),
        }
    }

    /// pub const NAME = union [(enum)] { .. }: an owned handle with a maker per field
    /// (NAME::f(v)); a tagged one's tag() (an enum of its tags) and as_f() -> payload? reads, a bare
    /// one's f() reads and set_f(v) (which makes f the active field)
    /// (false: one Volt can't have, its container's id `id`)
    fn union(&mut self, id: &str, def: TypeDef, own: &Owner, head: &[Tok], fields: Vec<(String, bool, Option<Ty>)>) -> bool {
        let u = head.iter().position(|x| *x == Tok::Id("union".into())).unwrap_or(0);
        let name = base(&own.key);
        let tag = match &head[u + 1..] {
            [] => None,
            // union(enum), union(enum(u8)): an enum of its fields' names, Zig's std.meta.Tag(NAME)
            [Tok::P(o), Tok::Id(e), .., Tok::P(c)] if o == "(" && e == "enum" && c == ")" => {
                let vs = fields.iter().enumerate().map(|(i, f)| (f.0.clone(), i as i128)).collect();
                let t = format!("{id}#(tag)");
                let key = self.key(&def.module, &format!("{name}_tag"));
                self.keys.insert(t.clone(), key.clone());
                self.m.types.push(TypeDef { name: key, variants: Some(vs), is_enum: true, clone: true, rust_name: Some(format!("std.meta.Tag({})", Zig::path(&def))), ..def.clone() });
                Some(Ty::Named(t))
            }
            // union(Tag): the file's enum
            [Tok::P(o), t @ .., Tok::P(c)] if o == "(" && c == ")" => match parse_ty(t, Env { find: Some(&|n| self.named(id, None, n)), ..Env::default() }) {
                Some(t @ Ty::Named(_)) => Some(t),
                _ => {
                    self.m.left_out.push(format!("{name} (a union whose tag type Volt can't name)"));
                    return false;
                }
            },
            _ => {
                self.m.left_out.push(format!("{name} (a union bolt can't read)"));
                return false;
            }
        };
        self.m.types.push(def);
        self.unions.insert(own.key.clone(), (tag.is_some(), fields.iter().map(|f| (f.0.clone(), f.2.clone())).collect()));
        // text, a slice or a pointer Volt passes is only lent for the call: the union would keep it
        let borrows = |t: &Ty| matches!(t, Ty::Str | Ty::String | Ty::Slice(..) | Ty::Ref(..));
        let borrows = |t: &Option<Ty>| matches!(t, Some(Ty::Opt(x)) if borrows(x)) || t.as_ref().is_some_and(borrows);
        // ...so a tagged union's maker copies it (text, numbers or text in a slice, what a pointer
        // points at), and the union frees the copy (vu_copy; model() drops a pointer to a type
        // that can't be copied)
        let copies = |t: &Ty| match t {
            Ty::Str => true,
            Ty::Slice(e, _) => matches!(**e, Ty::Prim(_) | Ty::Str),
            Ty::Ref(x, _) => matches!(**x, Ty::Prim(_) | Ty::Named(_)),
            _ => false,
        };
        let copies = |t: &Option<Ty>| match t {
            Some(Ty::Opt(x)) => copies(x),
            Some(x) => copies(x),
            None => false,
        };
        let sig = |n: String, recv: Recv, params: Vec<(String, Option<Ty>)>, ret: Option<Ty>, call: String, src: String| Sig { name: n, recv, params, ret, skip: None, src, generics: Vec::new(), thread_bounds: Vec::new(), field: false, call: Some(call) };
        let ms = self.m.methods.entry(own.key.clone()).or_default();
        for (k, (f, _, t)) in fields.iter().enumerate() {
            let unit = *t == Some(Ty::Unit);
            let plain = unquoted(f);
            let (arg, params) = if unit { ("{}", Vec::new()) } else { ("$0", vec![("v".to_string(), t.clone())]) };
            let lent = borrows(t);
            // the union Volt makes is marked the owner of its payload when it's a copy (or, in a bare
            // union, any payload: its drop frees the marked field's, vu_free); k + 1 names the field
            let val = if lent { format!("vu_copy({arg})") } else { arg.to_string() };
            let mark = lent || tag.is_none();
            if lent && !copies(t) {
                self.m.left_out.push(format!("{name}::{f} (its payload would borrow what Volt passes)"));
            } else if mark {
                ms.push(sig(f.clone(), Recv::None, params.clone(), Some(Ty::SelfTy), format!("=vu_pend({}, @unionInit($T, \"{plain}\", {val}))", k + 1), format!("{name}{{ .{f} = v }}{}", if lent { " (a copy of v, which the union frees)" } else { "" })));
            } else {
                ms.push(sig(f.clone(), Recv::None, params.clone(), Some(Ty::SelfTy), format!("=@unionInit($T, \"{plain}\", {arg})"), format!("{name}{{ .{f} = v }}")));
            }
            if unit && tag.is_some() {
                continue;
            }
            if tag.is_some() {
                ms.push(sig(format!("as_{plain}"), Recv::Ref, Vec::new(), t.clone().map(|t| Ty::Opt(Box::new(t))), format!("=if ($r.* == .{f}) $r.{f} else null"), format!("{name}.{f}, when it's the active field")));
            } else {
                if !unit {
                    ms.push(sig(f.clone(), Recv::Ref, Vec::new(), t.clone(), format!("=$r.{f}"), format!("{name}.{f} (reading a field that isn't the active one is a Zig safety check)")));
                }
                if lent && !copies(t) {
                    self.m.left_out.push(format!("{name}::set_{f} (its payload would borrow what Volt passes)"));
                    continue;
                }
                // (the payload Volt set before freed first)
                ms.push(sig(format!("set_{plain}"), Recv::Mut, params, Some(Ty::Unit), format!("=vu_set($T, $r, {}, @unionInit($T, \"{plain}\", {val}))", k + 1), format!("{name}{{ .{f} = v }}, the active field from now on")));
            }
        }
        if let Some(t) = tag {
            ms.push(sig("tag".into(), Recv::Ref, Vec::new(), Some(t), "=std.meta.activeTag($r.*)".into(), format!("std.meta.activeTag({name})")));
        }
        true
    }

    /// pub fn Name(comptime T: type, ..) type { .. return struct { .. }; }: a generic type (its
    /// parameters all comptime), Zig's Name(args) per instance
    fn type_fn(&mut self, scope: &str, named: Option<&str>, head: &[Tok], body: &[Tok], module: &[String]) {
        let mut s = sig_in(head, Env::default());
        if let Some(n) = named {
            s.name = n.to_string();
        }
        if s.skip.is_some() || s.params.iter().any(|(_, t)| !matches!(t, Some(Ty::Comptime(_)))) {
            self.m.left_out.push(format!("{} (a fn making a type, with a parameter that isn't comptime)", s.name));
            return;
        }
        // its struct: the body's `return [extern] struct { .. };`
        let mut c = Cur { t: body, i: 0 };
        let mut found = None;
        while c.i < body.len() && found.is_none() {
            if c.is_id("return") {
                c.i += 1;
                c.eat("extern");
                if c.is_id("struct") && matches!(body.get(c.i + 1), Some(Tok::P(p)) if p == "{") {
                    c.i += 1;
                    let o = c.i;
                    c.skip_group();
                    found = Some(&body[o + 1..c.i - 1]);
                }
                continue;
            }
            if c.is("{") || c.is("(") || c.is("[") {
                c.skip_group();
                continue;
            }
            c.i += 1;
        }
        let Some(b) = found else {
            self.m.left_out.push(format!("{} (a fn making a type: bolt reads one that returns struct {{ .. }})", s.name));
            return;
        };
        let gens: Vec<String> = s.generics.iter().filter(|g| !g.contains(':')).cloned().collect();
        let dir = self.scopes.borrow().get(scope).map(|s| s.dir.clone()).unwrap_or_default();
        let id = match head.get(1) {
            Some(Tok::Id(n)) => format!("{scope}#{n}"),
            _ => return,
        };
        self.open(&id, scope, &dir, &[Tok::Id("struct".into())], b);
        if self.keys.contains_key(&id) {
            self.m.left_out.push(format!("{} (a generic type Volt has already, as {})", s.name, self.keys[&id]));
            return;
        }
        let key = self.key(module, &s.name);
        self.keys.insert(id.clone(), key.clone());
        let fields = fields_in(b, Env { gens: &gens, find: Some(&|n| self.named(&id, Some(&id), n)), ..Env::default() }, false);
        self.m.fields.insert(key.clone(), fields.iter().flat_map(|(f, _, t)| field_fns(&s.name, f, t.as_ref())).collect());
        self.m.types.push(TypeDef { module: module.to_vec(), name: key.clone(), generic: true, fields: Some(fields), variants: None, is_enum: false, clone: false, opaque: false, params: s.generics.clone(), rust_name: None });
        self.container(&id, module, Some(&Owner { key, zig: s.name }), &gens);
    }
}

/// The instances voltc asked for (OUT/instances: a line per instance, the generic's path, then each
/// argument as Volt names it): a generic type's (NAME__ARGS, Zig's Name(args)) with its methods,
/// or a fn's (NAME__ARGS, its comptime parameters given the arguments); what each line made
fn instances(m: &mut Model, deinit: &mut BTreeMap<String, bool>, lines: &[String], alias: &str, skip: &BTreeMap<String, String>) -> Vec<Option<String>> {
    let mut types: BTreeMap<String, Vec<String>> = m.types.iter().map(|t| (t.name.clone(), t.module.clone())).collect();
    let mut made = Vec::new();
    for line in lines {
        made.push(None);
        let mut parts = line.split('\t');
        let Some(path) = parts.next().filter(|p| !p.is_empty()) else { continue };
        let args: Vec<&str> = parts.collect();
        let segs: Vec<String> = path.split("::").map(String::from).collect();
        let Some((name, owner)) = segs.split_last() else { continue };
        let what = format!("{path}<{}>", args.join(", "));
        // (a negative number is n and its digits, as voltc names it)
        let inst = format!("{name}__{}", args.iter().map(|a| a.strip_prefix('-').filter(|d| d.parse::<u128>().is_ok()).map_or_else(|| ident(a), |d| format!("n{d}"))).collect::<Vec<_>>().join("_"));
        // the arguments: each one's type (or value) and its Zig spelling
        let bind = |m: &mut Model, gs: &[String]| -> Option<(BTreeMap<String, Ty>, Vec<String>)> {
            if args.len() != gs.len() {
                m.left_out.push(format!("{what} (it takes {} arguments)", gs.len()));
                return None;
            }
            let mut subst = BTreeMap::new();
            let mut zig = Vec::new();
            for (g, a) in gs.iter().zip(&args) {
                let z = match g.split_once(':') {
                    // a value: a number
                    Some((g, _)) => {
                        let Ok(v) = a.parse::<i128>() else {
                            m.left_out.push(format!("{what} ({g} takes a number)"));
                            return None;
                        };
                        (g.trim().to_string(), v.to_string())
                    }
                    None => {
                        let t = match volt_ty(a, alias, &types) {
                            Some(Ty::String) => Ty::Str,
                            Some(Ty::Vec(e)) => Ty::Slice(e, false),
                            Some(t) => t,
                            None => {
                                m.left_out.push(format!("{what} (Volt's {a} has no Zig type here)"));
                                return None;
                            }
                        };
                        let Some(z) = zig_ty(&t, m) else {
                            m.left_out.push(format!("{what} (Volt's {a} has no Zig type here)"));
                            return None;
                        };
                        subst.insert(g.clone(), t);
                        (g.clone(), z)
                    }
                };
                subst.insert(format!("comptime {}", z.0), Ty::Comptime(z.1.clone()));
                zig.push(z.1);
            }
            Some((subst, zig))
        };
        // a generic type's instance: the type with its arguments in place, and its methods
        if let Some(gt) = m.types.iter().find(|t| t.module[..] == owner[..] && base(&t.name) == name && t.generic).cloned() {
            let inst = format!("{}{inst}", &gt.name[..gt.name.len() - name.len()]);
            if types.contains_key(&inst) {
                continue;
            }
            let Some((mut subst, zig)) = bind(m, &gt.params) else { continue };
            let mut d = gt.clone();
            d.name = inst.clone();
            d.generic = false;
            d.params.clear();
            d.rust_name = Some(format!("{name}({})", zig.join(", ")));
            d.fields = d.fields.map(|fs| fs.into_iter().map(|(n, p, t)| (n, p, t.map(|t| substitute(&t, &subst)))).collect());
            subst.insert(format!("type {}", gt.name), Ty::Named(inst.clone()));
            let put = |mut s: Sig| {
                s.params = s.params.iter().map(|(n, t)| (n.clone(), t.as_ref().map(|t| substitute(t, &subst)))).collect();
                s.ret = s.ret.as_ref().map(|t| substitute(t, &subst));
                s
            };
            let fields: Vec<Sig> = m.fields.get(&gt.name).cloned().unwrap_or_default().into_iter().map(put).collect();
            m.fields.insert(inst.clone(), fields);
            let mut ms: Vec<Sig> = Vec::new();
            for s in m.methods.get(&gt.name).cloned().unwrap_or_default() {
                if let Some(w) = skip.get(&format!("{line}::{}", s.name)) {
                    m.left_out.push(format!("{inst}::{} (zig: {w})", s.name));
                    continue;
                }
                ms.push(put(s));
            }
            if let Some(&a) = deinit.get(&gt.name) {
                deinit.insert(inst.clone(), a);
            }
            m.methods.insert(inst.clone(), ms);
            *made.last_mut().unwrap() = Some(inst.clone());
            types.insert(inst, d.module.clone());
            m.types.push(d);
            continue;
        }
        // a method of a type (the segment before it names one in that module), or a fn
        let method = owner.split_last().and_then(|(t, tm)| types.iter().find(|(key, m)| base(key) == t && m[..] == *tm)).map(|(key, _)| key.clone());
        let found = match &method {
            Some(t) => m.methods.get(t).and_then(|ms| ms.iter().find(|s| s.name == *name && !s.generics.is_empty())).cloned(),
            None => m.fns.iter().find(|(md, s)| md[..] == owner[..] && s.name == *name && !s.generics.is_empty()).map(|x| x.1.clone()),
        };
        let Some(g) = found else { continue };
        // (a line twice: two programs asked at once)
        let made_already = match &method {
            Some(t) => m.methods.get(t).is_some_and(|ms| ms.iter().any(|s| s.name == inst)),
            None => m.fns.iter().any(|(md, s)| md[..] == owner[..] && s.name == inst),
        };
        if made_already {
            continue;
        }
        let Some((subst, _)) = bind(m, &g.generics) else { continue };
        let mut s = g.clone();
        s.params = s.params.iter().map(|(n, t)| (n.clone(), t.as_ref().map(|t| substitute(t, &subst)))).collect();
        s.ret = s.ret.as_ref().map(|t| substitute(t, &subst));
        s.generics.clear();
        s.call = Some(name.clone());
        s.name = inst;
        s.src = format!("{} [{}]", s.src, g.generics.iter().zip(&args).map(|(p, a)| format!("{} = {a}", p.split(':').next().unwrap_or(p).trim())).collect::<Vec<_>>().join(", "));
        match method {
            Some(t) => m.methods.entry(t).or_default().push(s),
            None => m.fns.push((owner.to_vec(), s)),
        }
    }
    made
}

/// a type as Zig spells it from the shim (m is the user's file)
fn zig_ty(t: &Ty, m: &Model) -> Option<String> {
    Some(match t {
        Ty::Prim(p) => p.to_string(),
        Ty::Str => "[]const u8".into(),
        Ty::Slice(e, mutable) => format!("[]{}{}", if *mutable { "" } else { "const " }, zig_ty(e, m)?),
        Ty::Opt(e) => format!("?{}", zig_ty(e, m)?),
        Ty::Named(n) => Zig::path(m.types.iter().find(|t| t.name == *n)?),
        _ => return None,
    })
}

/// does a value of type t own anything: is it, or does it hold, one of `owns`?
fn holds(t: &Ty, owns: &BTreeSet<String>) -> bool {
    match t {
        Ty::Named(n) => owns.contains(n),
        Ty::Opt(x) | Ty::Res(x) | Ty::Ref(x, _) | Ty::Slice(x, _) => holds(x, owns),
        _ => false,
    }
}

/// is a result of type t only a look at what the function was given (a number, text, a const
/// slice, a plain value)?
fn reads(t: &Ty, owns: &BTreeSet<String>) -> bool {
    match t {
        Ty::Prim(_) | Ty::Str => true,
        Ty::Slice(_, mutable) => !mutable && !holds(t, owns),
        Ty::Named(_) => !holds(t, owns),
        Ty::Opt(x) | Ty::Res(x) => reads(x, owns),
        _ => false,
    }
}

/// methods of std's types that end nothing
const STD_READS: [&str; 59] = [
    "iterator", "next", "peek", "rest", "first", "last", "get", "getPtr", "getKey", "getEntry", "getIndex", "getLast", "getLastOrNull", "contains", "count", "capacity", "keys", "values", "keyIterator", "valueIterator", "eql", "hash", "order", "format", "print", "write", "writeAll", "writeByte", "writeInt", "writer", "flush", "isSet", "slice",
    "constSlice", "items", "at", "read", "load", "lock", "unlock", "tryLock", "lockShared", "unlockShared", "tryLockShared", "allocator", "alloc", "allocSentinel", "alignedAlloc", "create", "dupe", "dupeZ", "dupeSentinel", "max", "min", "index", "len", "update", "final", "finalResult",
];

/// where the group that ends at t[end] starts
fn opened(t: &[Tok], end: usize) -> Option<usize> {
    let mut depth = 0usize;
    for i in (0..=end).rev() {
        match &t[i] {
            Tok::P(x) if matches!(x.as_str(), ")" | "]" | "}") => depth += 1,
            Tok::P(x) if matches!(x.as_str(), "(" | "[" | "{") => depth = depth.saturating_sub(1),
            _ => {}
        }
        if depth == 0 {
            return Some(i);
        }
    }
    None
}

/// a name without its @"..."
fn unquoted(n: &str) -> &str {
    n.strip_prefix("@\"").and_then(|n| n.strip_suffix('"')).unwrap_or(n)
}

/// a handle's field f: f(), a copy of it (lent, where a method's pointer result would be), and
/// set_f(v), for a type the value can be moved into (one that borrows can't: Volt's text is freed)
fn field_fns(ty: &str, f: &str, t: Option<&Ty>) -> Vec<Sig> {
    let plain = unquoted(f);
    let sig = |name: String, recv: Recv, params, ret, call| Sig { name, recv, params, ret, skip: None, src: format!("{ty}'s field {plain}"), generics: Vec::new(), thread_bounds: Vec::new(), field: true, call: Some(call) };
    let (call, ret, set) = match t {
        Some(Ty::Named(_)) => (format!("=&$r.{f}"), t.cloned().map(|t| Ty::Ref(Box::new(t), true)), false),
        Some(Ty::Prim(_)) => (format!("=$r.{f}"), t.cloned(), true),
        Some(Ty::Opt(x)) if matches!(**x, Ty::Prim(_)) => (format!("=$r.{f}"), t.cloned(), true),
        Some(Ty::Str | Ty::String | Ty::Generic(_)) => (format!("=$r.{f}"), t.cloned(), false),
        Some(Ty::Slice(e, _)) if **e == Ty::Prim("u8") => (format!("=$r.{f}"), Some(Ty::Str), false),
        Some(Ty::Slice(e, _)) if matches!(**e, Ty::Prim(_) | Ty::Str | Ty::Named(_)) => (format!("=$r.{f}"), t.cloned(), false),
        Some(Ty::Opt(x)) if **x == Ty::Str => (format!("=$r.{f}"), t.cloned(), false),
        _ => return Vec::new(),
    };
    let mut out = vec![sig(plain.to_string(), Recv::Ref, Vec::new(), ret, call)];
    if set {
        out.push(sig(format!("set_{plain}"), Recv::Mut, vec![("value".to_string(), t.cloned())], Some(Ty::Unit), format!("=$r.{f} = $0")));
    }
    out
}

/// past a declaration: up to and past its `;` (or a block's end), groups included
fn skip_decl(c: &mut Cur) {
    while c.i < c.t.len() {
        if c.is(";") {
            c.i += 1;
            return;
        }
        if c.is("{") || c.is("(") || c.is("[") {
            let block = c.is("{");
            c.skip_group();
            // test "x" { } and comptime { } end at their block
            if block && !c.is(";") && !c.is(",") && !c.is(".") && !c.is("catch") && !c.is("orelse") && matches!(c.t.get(c.i), Some(Tok::Id(_)) | None) {
                return;
            }
            continue;
        }
        c.i += 1;
    }
}

/// an integer of an odd width (u3, i7, u24: 1 to 128 bits, not 8, 16, 32, 64 or 128): its name, as
/// Volt has it too
fn odd_exact(n: &str) -> Option<&'static str> {
    let bits: u32 = n.get(1..).filter(|d| !d.starts_with('0'))?.parse().ok()?;
    if !(1..=128).contains(&bits) || [8, 16, 32, 64, 128].contains(&bits) || !matches!(n.as_bytes()[0], b'u' | b'i') {
        return None;
    }
    // (bolt runs once: the few names it meets live as long as it)
    Some(Box::leak(n.to_string().into_boxed_str()))
}

/// an odd width's storage, the next integer up (C's ABI and an extern struct take only those); any
/// other type as it is
fn odd_store(x: &str) -> &str {
    if odd_exact(x).is_none() {
        return x;
    }
    let bits: u32 = x[1..].parse().unwrap_or(0);
    let at = [8, 16, 32, 64, 128].iter().position(|w| bits <= *w).unwrap_or(4);
    if x.starts_with('u') { ["u8", "u16", "u32", "u64", "u128"][at] } else { ["i8", "i16", "i32", "i64", "i128"][at] }
}

/// an odd width somewhere inside a slice, array, pointer, optional or collection
fn odd_inside(t: &Ty) -> bool {
    let odd = |e: &Ty| matches!(e, Ty::Prim(x) if odd_exact(x).is_some()) || odd_inside(e);
    match t {
        Ty::Slice(e, _) | Ty::Array(e, _) | Ty::Ptr(e, _) | Ty::Ref(e, _) | Ty::Opt(e) | Ty::Vec(e) | Ty::Res(e) => odd(e),
        Ty::Map(k, v) => odd(k) || odd(v),
        Ty::Tuple(es) => es.iter().any(|(_, e)| odd(e)),
        _ => false,
    }
}

/// a struct body's fields: name: Type [= default], (every Zig field is visible outside), read
/// in `env`; `units`: a bare name is a field of type void (a tagged
/// union's variant without a payload)
fn fields_in(b: &[Tok], env: Env, units: bool) -> Vec<(String, bool, Option<Ty>)> {
    let mut out = Vec::new();
    let mut c = Cur { t: b, i: 0 };
    while c.i < b.len() {
        if c.is_id("pub") || c.is_id("fn") || c.is_id("const") || c.is_id("var") || c.is_id("test") || c.is_id("comptime") || c.is_id("usingnamespace") {
            skip_decl(&mut c);
            continue;
        }
        let Some(name) = c.id() else {
            c.i += 1;
            continue;
        };
        if !c.eat(":") {
            if units && (c.i >= b.len() || c.eat(",")) {
                out.push((name, true, Some(Ty::Unit)));
            }
            continue;
        }
        let s = c.i;
        while c.i < b.len() && !c.is(",") && !c.is("=") {
            if c.is("(") || c.is("{") || c.is("[") {
                c.skip_group();
                continue;
            }
            c.i += 1;
        }
        // (a field's u3 is Volt's u3; the shim's extern struct holds it in a u8)
        let ty = parse_ty(&b[s..c.i], env);
        while c.i < b.len() && !c.is(",") {
            if c.is("(") || c.is("{") || c.is("[") {
                c.skip_group();
                continue;
            }
            c.i += 1;
        }
        c.i += 1;
        out.push((name, true, ty));
    }
    out
}

/// a fn's signature: `fn name(params) Ret`, read in `outer`. comptime parameters and anytype ones
/// make it generic
fn sig_in(head: &[Tok], outer: Env) -> Sig {
    let name = match head.get(1) {
        Some(Tok::Id(n)) => n.clone(),
        _ => String::new(),
    };
    let mut s = Sig { name, recv: Recv::None, params: Vec::new(), ret: None, skip: None, src: format!("pub {}", toks_line(head)), generics: Vec::new(), thread_bounds: Vec::new(), field: false, call: None };
    let mut c = Cur { t: head, i: 2 };
    if !c.is("(") {
        s.skip = Some("its parameters");
        return s;
    }
    let mut gens = outer.gens.to_vec();
    for (n, p) in c.group_items().into_iter().enumerate() {
        let comptime = matches!(p.first(), Some(Tok::Id(w)) if w == "comptime");
        let p: Vec<Tok> = p.into_iter().filter(|x| *x != Tok::Id("noalias".into()) && *x != Tok::Id("comptime".into())).collect();
        let Some(colon) = p.iter().position(|x| *x == Tok::P(":".into())) else {
            s.skip = Some(if !p.is_empty() && p.iter().all(|x| *x == Tok::P(".".into())) { "a variadic parameter (...)" } else { "a parameter" });
            continue;
        };
        let pname = match p.first() {
            Some(Tok::Id(x)) if colon == 1 && x != "_" => x.clone(),
            _ => format!("a{n}"),
        };
        if comptime {
            // comptime T: type is a type parameter; comptime n: usize a value one (its type a number)
            let pt = &p[colon + 1..];
            if matches!(pt, [Tok::Id(t)] if t == "type") {
                s.generics.push(pname.clone());
                gens.push(pname.clone());
            } else {
                match parse_ty(pt, outer) {
                    Some(Ty::Prim(x)) if x != "bool" && !x.starts_with('f') => s.generics.push(format!("{pname}: {x}")),
                    _ if matches!(pt, [Tok::Id(t)] if t == "comptime_int") => s.generics.push(format!("{pname}: i64")),
                    _ => s.skip = Some("a comptime parameter that isn't a type or an integer"),
                }
            }
            s.params.push((pname.clone(), Some(Ty::Comptime(pname))));
            continue;
        }
        if matches!(&p[colon + 1..], [Tok::Id(t)] if t == "anytype") {
            // a type parameter of its own, T_x (@TypeOf(x) names it)
            let g = format!("T_{pname}");
            s.generics.push(g.clone());
            gens.push(g.clone());
            s.params.push((pname, Some(Ty::Generic(g))));
            continue;
        }
        let ty = parse_ty(&p[colon + 1..], Env { gens: &gens, ..outer });
        // the first parameter of the owner's own type makes a method
        if n == 0 && outer.owner.is_some() {
            let recv = match &ty {
                Some(Ty::SelfTy) => Some(Recv::Value),
                Some(Ty::Ref(x, m)) if **x == Ty::SelfTy => Some(if *m { Recv::Mut } else { Recv::Ref }),
                _ => None,
            };
            if let Some(r) = recv {
                s.recv = r;
                continue;
            }
        }
        s.params.push((pname, ty));
    }
    let rest = &head[c.i..];
    // callconv(...) and the like before the return type
    let mut rc = Cur { t: rest, i: 0 };
    while rc.is_id("callconv") || rc.is_id("align") || rc.is_id("addrspace") || rc.is_id("linksection") {
        rc.i += 1;
        rc.skip_group();
    }
    s.ret = parse_ty(&rest[rc.i..], Env { gens: &gens, ..outer }).map(|t| match t {
        // bytes come back as text
        Ty::Slice(e, _) if *e == Ty::Prim("u8") => Ty::Str,
        Ty::Res(x) if matches!(&*x, Ty::Slice(e, _) if **e == Ty::Prim("u8")) => Ty::Res(Box::new(Ty::Str)),
        Ty::Opt(x) if matches!(&*x, Ty::Slice(e, _) if **e == Ty::Prim("u8")) => Ty::Opt(Box::new(Ty::Str)),
        t => t,
    });
    s
}

/// a list's items, split at its top-level commas (a trailing one ends it)
fn split_commas(t: &[Tok]) -> Vec<&[Tok]> {
    let (mut parts, mut start, mut depth) = (Vec::new(), 0, 0usize);
    for (i, x) in t.iter().enumerate() {
        match x {
            Tok::P(p) if matches!(p.as_str(), "(" | "[" | "{") => depth += 1,
            Tok::P(p) if matches!(p.as_str(), ")" | "]" | "}") => depth = depth.saturating_sub(1),
            Tok::P(p) if p == "," && depth == 0 => {
                parts.push(&t[start..i]);
                start = i + 1;
            }
            _ => {}
        }
    }
    if start < t.len() {
        parts.push(&t[start..]);
    }
    parts
}

/// a Zig type from its tokens, when it's one Volt can name (@TypeOf(x) of an anytype x is T_x)
fn parse_ty(t: &[Tok], env: Env) -> Option<Ty> {
    parse_ty_raw(t, env).filter(|t| !odd_inside(t))
}

fn parse_ty_raw(t: &[Tok], env: Env) -> Option<Ty> {
    let is = |i: usize, p: &str| matches!(t.get(i), Some(Tok::P(q)) if q == p);
    let (owner, gens) = (env.owner, env.gens);
    let parse_ty = |t: &[Tok]| parse_ty_raw(t, env);
    match t {
        [Tok::Id(n)] if gens.contains(n) => Some(Ty::Generic(n.clone())),
        [Tok::Id(f), Tok::P(a), Tok::Id(x), Tok::P(b)] if f == "@TypeOf" && a == "(" && b == ")" && gens.contains(&format!("T_{x}")) => Some(Ty::Generic(format!("T_{x}"))),
        // Name(T) in its own struct: Self
        [Tok::Id(n), Tok::P(a), .., Tok::P(b)] if owner == Some(n.as_str()) && a == "(" && b == ")" => Some(Ty::SelfTy),
        [Tok::Id(v)] if v == "void" => Some(Ty::Unit),
        [Tok::P(q), rest @ ..] if q == "?" => Some(Ty::Opt(Box::new(parse_ty(rest)?))),
        [Tok::P(q), rest @ ..] if q == "!" => Some(Ty::Res(Box::new(parse_ty(rest)?))),
        [Tok::P(q), rest @ ..] if q == "*" => {
            let (mutable, rest) = match rest {
                [Tok::Id(c), rest @ ..] if c == "const" => (false, rest),
                _ => (true, rest),
            };
            if let [Tok::Id(f), Tok::P(a), ..] = rest {
                if f == "fn" && a == "(" {
                    let mut c = Cur { t: rest, i: 1 };
                    c.skip_group();
                    // (a callconv: the wrapper the shim passes has Zig's)
                    if mutable || matches!(rest.get(c.i), Some(Tok::Id(cc)) if cc == "callconv") {
                        return None;
                    }
                    let ps = split_commas(&rest[2..c.i - 1]).into_iter().map(|p| {
                        let p = if p.get(1) == Some(&Tok::P(":".into())) { &p[2..] } else { p };
                        parse_ty(p).filter(|t| matches!(t, Ty::Prim(_) | Ty::Str))
                    });
                    let ps = ps.collect::<Option<Vec<_>>>()?;
                    let r = parse_ty(&rest[c.i..]).filter(|t| matches!(t, Ty::Prim(_) | Ty::Unit))?;
                    return Some(Ty::Fn(ps, Box::new(r), FnPass::Ref, false));
                }
            }
            match parse_ty(rest)? {
                x @ (Ty::Named(_) | Ty::SelfTy | Ty::Prim(_) | Ty::Vec(_) | Ty::Map(..)) => Some(Ty::Ref(Box::new(x), mutable)),
                _ => None,
            }
        }
        // [N]T and @Vector(N, T): a fixed array of numbers
        [Tok::P(a), Tok::Num(n), Tok::P(b), rest @ ..] if a == "[" && b == "]" => match parse_ty(rest)? {
            e @ Ty::Prim(_) => Some(Ty::Array(Box::new(e), n.replace('_', "").parse().ok()?)),
            _ => None,
        },
        [Tok::Id(f), Tok::P(a), Tok::Num(n), Tok::P(c), rest @ .., Tok::P(b)] if f == "@Vector" && a == "(" && c == "," && b == ")" => match parse_ty(rest)? {
            e @ Ty::Prim(_) => Some(Ty::Array(Box::new(e), n.replace('_', "").parse().ok()?)),
            _ => None,
        },
        // [*:0]const u8: a C string, text (Ty::String: the shim adds the 0); [*]T and [*c]T of a
        // number: Volt's T*
        [Tok::P(a), Tok::P(st), Tok::P(col), Tok::Num(z), Tok::P(b), rest @ ..] if a == "[" && st == "*" && col == ":" && z == "0" && b == "]" => {
            let rest = if matches!(rest.first(), Some(Tok::Id(c)) if c == "const") { &rest[1..] } else { rest };
            (parse_ty(rest)? == Ty::Prim("u8")).then_some(Ty::String)
        }
        [Tok::P(a), Tok::P(st), more @ ..] if a == "[" && st == "*" && matches!(more, [Tok::P(b), ..] | [Tok::Id(_), Tok::P(b), ..] if b == "]") => {
            let rest = if matches!(more.first(), Some(Tok::Id(c)) if c == "c") { &more[2..] } else { &more[1..] };
            let (mutable, rest) = match rest {
                [Tok::Id(c), rest @ ..] if c == "const" => (false, rest),
                rest => (true, rest),
            };
            match parse_ty(rest)? {
                e @ Ty::Prim(_) => Some(Ty::Ptr(Box::new(e), mutable)),
                _ => None,
            }
        }
        // struct { A, B }: a tuple (a struct with named fields isn't one)
        [Tok::Id(k), Tok::P(a), inner @ .., Tok::P(b)] if k == "struct" && a == "{" && b == "}" => {
            let parts = split_commas(inner);
            if parts.len() < 2 || parts.iter().any(|p| p.get(1) == Some(&Tok::P(":".into()))) {
                return None;
            }
            Some(Ty::Tuple(parts.iter().map(|p| parse_ty(p).map(|t| (String::new(), t))).collect::<Option<Vec<_>>>()?))
        }
        // std's containers of numbers: Volt's std::vec and std::map (copies)
        [Tok::Id(sd), Tok::P(d), Tok::Id(c), Tok::P(a), inner @ .., Tok::P(b)] if sd == "std" && d == "." && a == "(" && b == ")" => {
            let args: Vec<Ty> = split_commas(inner).iter().map(|p| parse_ty(p)).collect::<Option<_>>()?;
            match (c.as_str(), &args[..]) {
                // (of numbers, or of the file's structs: param and out take the plain ones)
                ("ArrayList", [e @ (Ty::Prim(_) | Ty::Named(_))]) => Some(Ty::Vec(Box::new(e.clone()))),
                ("AutoHashMap", [k @ Ty::Prim(_), v @ Ty::Prim(_)]) => Some(Ty::Map(Box::new(k.clone()), Box::new(v.clone()))),
                ("StringHashMap", [v @ Ty::Prim(_)]) => Some(Ty::Map(Box::new(Ty::String), Box::new(v.clone()))),
                _ => None,
            }
        }
        _ if is(0, "[") && is(1, "]") => {
            let (mutable, rest) = match &t[2..] {
                [Tok::Id(c), rest @ ..] if c == "const" => (false, rest),
                rest => (true, rest),
            };
            match parse_ty(rest)? {
                Ty::Prim("u8") if !mutable => Some(Ty::Str),
                e @ (Ty::Prim(_) | Ty::Str | Ty::Generic(_) | Ty::Named(_)) => Some(Ty::Slice(Box::new(e), mutable)),
                _ => None,
            }
        }
        _ => {
            // E!T: an error set before the !
            if let Some(bang) = t.iter().position(|x| *x == Tok::P("!".into())) {
                return Some(Ty::Res(Box::new(parse_ty(&t[bang + 1..])?)));
            }
            if let [Tok::Id(f), Tok::P(a), Tok::P(b)] = t {
                if f == "@This" && a == "(" && b == ")" {
                    return Some(Ty::SelfTy);
                }
            }
            // a name, maybe dotted (std.mem.Allocator, shapes.Shape)
            if t.is_empty() || t.iter().enumerate().any(|(i, x)| if i % 2 == 0 { !matches!(x, Tok::Id(_)) } else { *x != Tok::P(".".into()) }) {
                return None;
            }
            let Some(Tok::Id(name)) = t.last() else { return None };
            if let (Some(find), true) = (env.find, name != "Self") {
                let path = dotted(t)?;
                if let Some(t) = find(&path.iter().map(String::as_str).collect::<Vec<_>>()) {
                    return Some(t);
                }
            }
            Some(match name.as_str() {
                "Allocator" => Ty::Alloc,
                "Self" => Ty::SelfTy,
                "c_int" => Ty::Prim("i32"),
                "c_uint" => Ty::Prim("u32"),
                // (C's long is 32 bits on Windows and 32-bit systems; bolt builds for the system it runs on)
                "c_long" if std::mem::size_of::<std::ffi::c_long>() == 4 => Ty::Prim("i32"),
                "c_ulong" if std::mem::size_of::<std::ffi::c_ulong>() == 4 => Ty::Prim("u32"),
                "c_long" | "c_longlong" => Ty::Prim("i64"),
                "c_ulong" | "c_ulonglong" => Ty::Prim("u64"),
                "c_short" => Ty::Prim("i16"),
                "c_ushort" => Ty::Prim("u16"),
                "c_char" => Ty::Prim("u8"),
                n if owner == Some(n) => Ty::SelfTy,
                n => match prim(n).or_else(|| odd_exact(n)) {
                    Some(p) => Ty::Prim(p),
                    None if ["type", "comptime_int", "comptime_float", "noreturn", "anyopaque", "anyerror"].contains(&n) => return None,
                    // (a name that leads nowhere bolt sees: another package's)
                    None if env.find.is_some() => return None,
                    None => Ty::Named(n.to_string()),
                },
            })
        }
    }
}

// ---------- the shim, in Zig ----------

struct Zig {
    /// types with a deinit, and whether it takes an allocator
    deinit: std::collections::BTreeMap<String, bool>,
    /// opaque types (Volt borrows them, never frees them)
    opaques: BTreeSet<String>,
    /// tagged unions: how many fields, and those whose payload has a deinit (whether it takes the
    /// allocator, whether the payload is an optional of it): dropping one deinits its active payload
    unions: BTreeMap<String, (usize, Vec<(String, bool, bool)>)>,
    /// unions whose handles Volt may mark the owner of a payload (vu_): every bare union, and a
    /// tagged one with a text, slice or pointer payload; their drop frees it, their clone copies
    /// it, the shim's handle store adopts a maker's mark and a move to Zig forgets it
    tracked: BTreeSet<String>,
}

impl Zig {
    /// the Zig path of a named type, from the shim (m is the user's file)
    fn path(def: &TypeDef) -> String {
        // a union(enum)'s tag type: std.meta.Tag(m.U)
        if let Some(r) = def.rust_name.as_ref().filter(|r| r.starts_with("std.")) {
            return r.clone();
        }
        let mut p = vec!["m".to_string()];
        p.extend(def.module.iter().cloned());
        // a generic type's instance: Name(args)
        p.push(def.rust_name.clone().unwrap_or_else(|| base(&def.name).to_string()));
        p.join(".")
    }
}

impl Lang for Zig {
    fn short(&self) -> &'static str {
        "zig"
    }

    fn name(&self) -> &'static str {
        "Zig"
    }

    fn by_value_moves(&self, ti: &TypeInfo) -> bool {
        // a type that frees what it holds: its value moves, so it's freed once
        ti.def.opaque
    }

    fn param(&self, g: &Gen, t: &Ty, a: &str) -> Option<ShimParam> {
        let mut p = ShimParam::default();
        match t {
            Ty::Alloc => p.arg = "alloc".into(),
            Ty::Comptime(z) => p.arg = z.clone(),
            Ty::Prim(x) => {
                // (an odd width in its storage, into its own width: Volt's value is in range)
                p.params.push(format!("{a}: {}", odd_store(x)));
                p.arg = if odd_exact(x).is_some() { format!("@intCast({a})") } else { a.to_string() };
            }
            Ty::Str => {
                p.params.extend([format!("{a}: ?[*]const u8"), format!("{a}_n: usize")]);
                p.arg = format!("s({a}, {a}_n)");
            }
            Ty::Slice(e, mutable) => match &**e {
                Ty::Prim(x) => {
                    if *mutable {
                        p.params.extend([format!("{a}: ?[*]{x}"), format!("{a}_n: usize")]);
                        p.arg = format!("slm({x}, {a}, {a}_n)");
                    } else {
                        p.params.extend([format!("{a}: ?[*]const {x}"), format!("{a}_n: usize")]);
                        p.arg = format!("sl({x}, {a}, {a}_n)");
                    }
                }
                Ty::Str if !mutable => {
                    p.params.extend([format!("{a}: ?[*]const VoltStr"), format!("{a}_n: usize")]);
                    p.pre.extend([format!("const {a}_v = strs({a}, {a}_n);"), format!("defer alloc.free({a}_v);")]);
                    p.arg = format!("{a}_v");
                }
                // the file's plain structs: Volt's mirrors, copied into a Zig slice (written back
                // when the slice is mutable)
                Ty::Named(_) => {
                    let ti = g.info(e).filter(|ti| ti.kind == Kind::Plain)?;
                    let (zp, mg) = (Self::path(&ti.def), Gen::mangle(&ti.def));
                    p.params.extend([format!("{a}: ?[*]V_{mg}"), format!("{a}_n: usize")]);
                    p.pre.extend([
                        format!("const {a}_v = alloc.alloc({zp}, {a}_n) catch @panic(\"out of memory\");"),
                        format!("defer alloc.free({a}_v);"),
                        format!("for (slm(V_{mg}, {a}, {a}_n), 0..) |x, i| {a}_v[i] = from_{mg}(x);"),
                    ]);
                    if *mutable {
                        p.post.push(format!("for ({a}_v, 0..) |x, i| slm(V_{mg}, {a}, {a}_n)[i] = to_{mg}(x);"));
                    }
                    p.arg = format!("{a}_v");
                }
                _ => return None,
            },
            // a C string: Volt's text, copied with the 0 Zig expects
            Ty::String => {
                p.params.extend([format!("{a}: ?[*]const u8"), format!("{a}_n: usize")]);
                p.pre.extend([format!("const {a}_z = alloc.dupeSentinel(u8, s({a}, {a}_n), 0) catch @panic(\"out of memory\");"), format!("defer alloc.free({a}_z);")]);
                p.arg = format!("{a}_z.ptr");
            }
            // [*]T of a number: Volt's T*, which mustn't be null
            Ty::Ptr(x, mutable) => {
                let Ty::Prim(x) = **x else { return None };
                p.params.push(format!("{a}: ?[*]{}{x}", if *mutable { "" } else { "const " }));
                p.arg = format!("{a}.?");
            }
            // a tuple struct: its elements, each a parameter of its own
            Ty::Tuple(es) => {
                let mut args = Vec::new();
                for (k, (_, et)) in es.iter().enumerate() {
                    let sub = self.param(g, et, &format!("{a}_{k}"))?;
                    p.params.extend(sub.params);
                    p.pre.extend(sub.pre);
                    p.post.extend(sub.post);
                    args.push(sub.arg);
                }
                p.arg = format!(".{{ {} }}", args.join(", "));
            }
            // [N]T: Volt's T[..], which must hold N
            Ty::Array(e, n) => {
                let Ty::Prim(x) = **e else { return None };
                p.params.extend([format!("{a}: ?[*]const {x}"), format!("{a}_n: usize")]);
                p.pre.push(format!("if ({a}_n != {n}) std.debug.panic(\"an array of {n} given {{d}} elements\", .{{{a}_n}});"));
                p.arg = format!("sl({x}, {a}, {a}_n)[0..{n}].*");
            }
            // *const std.ArrayList(T): a list made from Volt's T[..] for the call; *std.ArrayList(T):
            // Volt's std::vec<T>&, the list's items copied back when the call ends (an error too)
            // (*const std.ArrayList of the file's plain struct: one of Volt's mirrors' conversions)
            Ty::Ref(l, false) if matches!(&**l, Ty::Vec(e) if matches!(**e, Ty::Named(_))) => {
                let Ty::Vec(e) = &**l else { return None };
                let ti = g.info(e).filter(|ti| ti.kind == Kind::Plain)?;
                let (zp, mg) = (Self::path(&ti.def), Gen::mangle(&ti.def));
                p.params.extend([format!("{a}: ?[*]V_{mg}"), format!("{a}_n: usize")]);
                p.pre.extend([
                    format!("var {a}_l: std.ArrayList({zp}) = .empty;"),
                    format!("defer {a}_l.deinit(alloc);"),
                    format!("{a}_l.ensureTotalCapacity(alloc, {a}_n) catch @panic(\"out of memory\");"),
                    format!("for (slm(V_{mg}, {a}, {a}_n)) |{a}_x| {a}_l.appendAssumeCapacity(from_{mg}({a}_x));"),
                ]);
                p.arg = format!("&{a}_l");
            }
            Ty::Ref(l, mutable) if matches!(**l, Ty::Vec(_)) => {
                let Ty::Vec(e) = &**l else { return None };
                let Ty::Prim(x) = **e else { return None };
                p.params.extend([format!("{a}: ?[*]const {x}"), format!("{a}_n: usize")]);
                p.pre.push(format!("var {a}_l: std.ArrayList({x}) = .empty;"));
                if *mutable {
                    p.params.extend([format!("{a}_o: *?[*]{x}"), format!("{a}_on: *usize")]);
                    p.pre.push(format!("defer {{\n        put_copy({x}, {a}_l.items, {a}_o, {a}_on);\n        {a}_l.deinit(alloc);\n    }}"));
                } else {
                    p.pre.push(format!("defer {a}_l.deinit(alloc);"));
                }
                p.pre.push(format!("{a}_l.appendSlice(alloc, sl({x}, {a}, {a}_n)) catch @panic(\"out of memory\");"));
                p.arg = format!("&{a}_l");
            }
            // *const std.AutoHashMap(K, V) or StringHashMap(V): a map made from Volt's entries
            Ty::Ref(m, false) if matches!(**m, Ty::Map(..)) => {
                let Ty::Map(k, v) = &**m else { return None };
                let Ty::Prim(vx) = **v else { return None };
                let (mt, kp, key) = match **k {
                    Ty::String => (format!("std.StringHashMap({vx})"), "VoltStr".to_string(), format!("s({a}_k.?[{a}_i].p, {a}_k.?[{a}_i].n)")),
                    Ty::Prim(kx) => (format!("std.AutoHashMap({kx}, {vx})"), kx.to_string(), format!("{a}_k.?[{a}_i]")),
                    _ => return None,
                };
                p.params.extend([format!("{a}_k: ?[*]const {kp}"), format!("{a}_v: ?[*]const {vx}"), format!("{a}_n: usize")]);
                p.pre.extend([
                    format!("var {a}_m = {mt}.init(alloc);"),
                    format!("defer {a}_m.deinit();"),
                    format!("for (0..{a}_n) |{a}_i| {a}_m.put({key}, {a}_v.?[{a}_i]) catch @panic(\"out of memory\");"),
                ]);
                p.arg = format!("&{a}_m");
            }
            // a fn pointer: a wrapper fn that calls Volt's closure through Gen's trampoline, the
            // closure in a threadlocal for the call (saved and restored around it: a nested call
            // has its own); a bare fn pointer carries no data, so Zig may call it only while the
            // call runs (after, the wrapper finds none: a null unwrap)
            Ty::Fn(ps, r, FnPass::Ref, _) => {
                let (mut zps, mut cps, mut cargs) = (Vec::new(), Vec::new(), Vec::new());
                for (k, pt) in ps.iter().enumerate() {
                    match pt {
                        Ty::Prim(x) => {
                            zps.push(format!("x{k}: {x}"));
                            cps.push(x.to_string());
                            cargs.push(format!("x{k}"));
                        }
                        Ty::Str => {
                            zps.push(format!("x{k}: []const u8"));
                            cps.extend(["?[*]const u8".to_string(), "usize".to_string()]);
                            cargs.extend([format!("x{k}.ptr"), format!("x{k}.len")]);
                        }
                        _ => return None,
                    }
                }
                let zr = match &**r {
                    Ty::Unit => "void",
                    Ty::Prim(x) => x,
                    _ => return None,
                };
                let cps: String = cps.iter().map(|c| format!(", {c}")).collect();
                let cargs: String = cargs.iter().map(|c| format!(", {c}")).collect();
                p.params.extend([format!("{a}: ?*const anyopaque"), format!("{a}_env: ?*anyopaque")]);
                p.pre.extend([
                    format!("const {a}_W = struct {{\n        threadlocal var vf: ?*const fn (?*anyopaque{cps}) callconv(.c) {zr} = null;\n        threadlocal var venv: ?*anyopaque = null;\n        fn call({}) {zr} {{\n            return vf.?(venv{cargs});\n        }}\n    }};", zps.join(", ")),
                    format!("const {a}_sf = {a}_W.vf;"),
                    format!("const {a}_se = {a}_W.venv;"),
                    format!("defer {{\n        {a}_W.vf = {a}_sf;\n        {a}_W.venv = {a}_se;\n    }}"),
                    format!("{a}_W.vf = @ptrCast({a});"),
                    format!("{a}_W.venv = {a}_env;"),
                ]);
                p.arg = format!("&{a}_W.call");
            }
            // *std.AutoHashMap or *std.StringHashMap: the map *const gets, its entries copied out when
            // the call ends (before it's freed), as a map result's are
            Ty::Ref(m, true) if matches!(**m, Ty::Map(..)) => {
                let mut q = self.param(g, &Ty::Ref(m.clone(), false), a)?;
                let x = self.out(g, m, &format!("{a}_r"), false)?;
                q.params.extend(x.params);
                q.pre.push(format!("defer {}", x.store.replace("$v", &format!("{a}_m"))));
                return Some(q);
            }
            // *T of a number: Volt's, which the call may change; *const T: its value's copy
            Ty::Ref(x, mutable) if matches!(**x, Ty::Prim(_)) => {
                let Ty::Prim(x) = **x else { return None };
                if *mutable {
                    p.params.push(format!("{a}: *{x}"));
                    p.arg = a.to_string();
                } else {
                    p.params.push(format!("{a}: {x}"));
                    p.arg = format!("&{a}");
                }
            }
            Ty::Opt(inner) => match &**inner {
                Ty::Prim(x) => {
                    p.params.extend([format!("{a}_has: bool"), format!("{a}: {x}")]);
                    p.arg = format!("if ({a}_has) {a} else null");
                }
                Ty::Str => {
                    p.params.extend([format!("{a}: ?[*]const u8"), format!("{a}_n: usize")]);
                    p.arg = format!("if ({a}) |{a}_q| {a}_q[0..{a}_n] else null");
                }
                Ty::String => {
                    p.params.extend([format!("{a}: ?[*]const u8"), format!("{a}_n: usize")]);
                    p.pre.extend([
                        format!("const {a}_z = if ({a}) |{a}_q| (alloc.dupeSentinel(u8, {a}_q[0..{a}_n], 0) catch @panic(\"out of memory\")) else null;"),
                        format!("defer if ({a}_z) |{a}_w| alloc.free({a}_w);"),
                    ]);
                    p.arg = format!("if ({a}_z) |{a}_w| {a}_w.ptr else null");
                }
                _ => return None,
            },
            Ty::Named(_) | Ty::Ref(..) => {
                let (named, by_ref, mutable) = match t {
                    Ty::Ref(x, m) => (&**x, true, *m),
                    x => (x, false, false),
                };
                let ti = g.info(named)?;
                let (zp, mg) = (Self::path(&ti.def), Gen::mangle(&ti.def));
                match ti.kind {
                    Kind::Plain => {
                        p.params.push(format!("{a}: *V_{mg}"));
                        if mutable {
                            p.pre.push(format!("var {a}_v = from_{mg}({a}.*);"));
                            p.arg = format!("&{a}_v");
                            p.post.push(format!("{a}.* = to_{mg}({a}_v);"));
                        } else if by_ref {
                            p.pre.push(format!("const {a}_v = from_{mg}({a}.*);"));
                            p.arg = format!("&{a}_v");
                        } else {
                            p.arg = format!("from_{mg}({a}.*)");
                        }
                    }
                    Kind::Handle => {
                        p.params.push(format!("{a}: *anyopaque"));
                        let ptr = format!("@as(*{zp}, @ptrCast(@alignCast({a})))");
                        if by_ref {
                            p.arg = ptr;
                        } else if ti.def.opaque {
                            // moved: the value comes out of its box, which is freed
                            p.pre.extend([format!("const {a}_p: *{zp} = @ptrCast(@alignCast({a}));"), format!("const {a}_v = {a}_p.*;")]);
                            // (what Volt owned in it goes with it)
                            if self.tracked.contains(&ti.def.name) {
                                p.pre.push(format!("vu_forget({a}_p);"));
                            }
                            p.pre.push(format!("alloc.destroy({a}_p);"));
                            p.arg = format!("{a}_v");
                        } else {
                            p.arg = format!("{ptr}.*");
                        }
                    }
                    Kind::Enum => {
                        if mutable {
                            return None;
                        }
                        p.params.push(format!("{a}: i64"));
                        if by_ref {
                            p.pre.push(format!("const {a}_v = of_tag({zp}, {a});"));
                            p.arg = format!("&{a}_v");
                        } else {
                            p.arg = format!("of_tag({zp}, {a})");
                        }
                    }
                }
            }
            _ => return None,
        }
        Some(p)
    }

    fn receiver(&self, _g: &Gen, ti: &TypeInfo, recv: Recv) -> Option<ShimParam> {
        let (zp, mg) = (Self::path(&ti.def), Gen::mangle(&ti.def));
        let mut p = ShimParam::default();
        match ti.kind {
            Kind::Plain => {
                p.params.push(format!("this: *V_{mg}"));
                match recv {
                    Recv::Mut => {
                        p.pre.push(format!("var this_v = from_{mg}(this.*);"));
                        p.post.push(format!("this.* = to_{mg}(this_v);"));
                    }
                    _ => p.pre.push(format!("const this_v = from_{mg}(this.*);")),
                }
                p.arg = "this_v".into();
            }
            Kind::Handle => {
                p.params.push("this: *anyopaque".into());
                if recv == Recv::Value && ti.def.opaque {
                    p.pre.extend([format!("const this_p: *{zp} = @ptrCast(@alignCast(this));"), "const this_v = this_p.*;".to_string(), "alloc.destroy(this_p);".to_string()]);
                    p.arg = "this_v".into();
                } else {
                    p.arg = format!("@as(*{zp}, @ptrCast(@alignCast(this)))");
                }
            }
            Kind::Enum => {
                if recv == Recv::Mut {
                    return None;
                }
                p.params.push("this: i64".into());
                p.pre.push(format!("const this_v = of_tag({zp}, this);"));
                p.arg = "this_v".into();
            }
        }
        Some(p)
    }

    fn out(&self, g: &Gen, t: &Ty, o: &str, owned: bool) -> Option<ShimOut> {
        let put = if owned { "put_owned" } else { "put_copy" };
        Some(match t {
            Ty::Prim(x) => ShimOut { params: vec![format!("{o}: *{}", odd_store(x))], store: format!("{o}.* = $v;") },
            Ty::Str => ShimOut { params: vec![format!("{o}: *?[*]u8"), format!("{o}_n: *usize")], store: format!("{put}(u8, $v, {o}, {o}_n);") },
            Ty::Slice(e, _) => match **e {
                Ty::Prim(x) => ShimOut { params: vec![format!("{o}: *?[*]{x}"), format!("{o}_n: *usize")], store: format!("{put}({x}, $v, {o}, {o}_n);") },
                Ty::Named(_) => {
                    let ti = g.info(e).filter(|ti| ti.kind == Kind::Plain)?;
                    let mg = Gen::mangle(&ti.def);
                    let free = if owned { " alloc.free($v);" } else { "" };
                    ShimOut { params: vec![format!("{o}: *?[*]V_{mg}"), format!("{o}_n: *usize")], store: format!("{{ const {o}_d = alloc.alloc(V_{mg}, $v.len) catch @panic(\"out of memory\"); for ($v, 0..) |x, i| {o}_d[i] = to_{mg}(x); {o}.* = {o}_d.ptr; {o}_n.* = {o}_d.len;{free} }}") }
                }
                _ => return None,
            },
            // (a @Vector too, as its array)
            Ty::Array(e, n) => {
                let Ty::Prim(x) = **e else { return None };
                ShimOut { params: vec![format!("{o}: *?[*]{x}"), format!("{o}_n: *usize")], store: format!("put_copy({x}, &@as([{n}]{x}, $v), {o}, {o}_n);") }
            }
            // std.ArrayList(T): its items copied
            Ty::Vec(e) => {
                let (bind, free) = if owned { ("var", format!(" {o}_l.deinit(alloc);")) } else { ("const", String::new()) };
                if let Ty::Named(_) = **e {
                    // (of the file's plain struct: its mirrors)
                    let ti = g.info(e).filter(|ti| ti.kind == Kind::Plain)?;
                    let mg = Gen::mangle(&ti.def);
                    return Some(ShimOut { params: vec![format!("{o}: *?[*]V_{mg}"), format!("{o}_n: *usize")], store: format!("{{ {bind} {o}_l = $v; const {o}_d = alloc.alloc(V_{mg}, {o}_l.items.len) catch @panic(\"out of memory\"); for ({o}_l.items, 0..) |{o}_x, {o}_i| {o}_d[{o}_i] = to_{mg}({o}_x); {o}.* = {o}_d.ptr; {o}_n.* = {o}_d.len;{free} }}") });
                }
                let Ty::Prim(x) = **e else { return None };
                ShimOut { params: vec![format!("{o}: *?[*]{x}"), format!("{o}_n: *usize")], store: format!("{{ {bind} {o}_l = $v; put_copy({x}, {o}_l.items, {o}, {o}_n);{free} }}") }
            }
            // a hash map: its keys and values as two arrays (text keys copied)
            Ty::Map(k, v) => {
                let Ty::Prim(vx) = **v else { return None };
                let (kp, key) = match **k {
                    Ty::String => ("VoltOwnedStr".to_string(), format!("own_str({o}_e.key_ptr.*)")),
                    Ty::Prim(kx) => (kx.to_string(), format!("{o}_e.key_ptr.*")),
                    _ => return None,
                };
                let (bind, free) = if owned { ("var", format!(" {o}_m.deinit();")) } else { ("const", String::new()) };
                ShimOut {
                    params: vec![format!("{o}k: *?[*]{kp}"), format!("{o}k_n: *usize"), format!("{o}v: *?[*]{vx}"), format!("{o}v_n: *usize")],
                    store: format!("{{ {bind} {o}_m = $v; const {o}_c = {o}_m.count(); const {o}_ks = alloc.alloc({kp}, {o}_c) catch @panic(\"out of memory\"); const {o}_vs = alloc.alloc({vx}, {o}_c) catch @panic(\"out of memory\"); var {o}_it = {o}_m.iterator(); var {o}_i: usize = 0; while ({o}_it.next()) |{o}_e| : ({o}_i += 1) {{ {o}_ks[{o}_i] = {key}; {o}_vs[{o}_i] = {o}_e.value_ptr.*; }} {o}k.* = {o}_ks.ptr; {o}k_n.* = {o}_c; {o}v.* = {o}_vs.ptr; {o}v_n.* = {o}_c;{free} }}"),
                }
            }
            // a C string: a copy of its text (the string freed when the call gave it over)
            Ty::String => {
                let free = if owned { " alloc.free(std.mem.span($v));" } else { "" };
                ShimOut { params: vec![format!("{o}: *?[*]u8"), format!("{o}_n: *usize")], store: format!("put_copy(u8, std.mem.span($v), {o}, {o}_n);{free}") }
            }
            Ty::Ptr(x, _) => {
                let Ty::Prim(x) = **x else { return None };
                ShimOut { params: vec![format!("{o}: *?[*]{x}")], store: format!("{o}.* = @constCast($v);") }
            }
            Ty::Tuple(es) => {
                let (mut params, mut stores) = (Vec::new(), Vec::new());
                for (k, (_, et)) in es.iter().enumerate() {
                    let x = self.out(g, et, &format!("{o}{k}"), owned)?;
                    params.extend(x.params);
                    stores.push(x.store.replace("$v", &format!("$v[{k}]")));
                }
                ShimOut { params, store: format!("{{ {} }}", stores.join(" ")) }
            }
            Ty::Named(_) => {
                let ti = g.info(t)?;
                let (zp, mg) = (Self::path(&ti.def), Gen::mangle(&ti.def));
                match ti.kind {
                    Kind::Plain => ShimOut { params: vec![format!("{o}: *V_{mg}")], store: format!("{o}.* = to_{mg}($v);") },
                    Kind::Handle => {
                        // (a union a maker marked: the box is its owner, vu_adopt)
                        let adopt = if self.tracked.contains(&ti.def.name) { format!(" vu_adopt({o}_p);") } else { String::new() };
                        ShimOut { params: vec![format!("{o}: *?*anyopaque")], store: format!("{{ const {o}_p = alloc.create({zp}) catch @panic(\"out of memory\"); {o}_p.* = $v;{adopt} {o}.* = {o}_p; }}") }
                    }
                    Kind::Enum => ShimOut { params: vec![format!("{o}: *i64")], store: format!("{o}.* = tag_of($v);") },
                }
            }
            // a pointer: a handle borrowing what it points at (a mutable one, or one to a type
            // that can't be copied), else a copy, as Volt's side takes it
            Ty::Ref(x, mutable) => {
                let ti = g.info(x)?;
                let (zp, mg) = (Self::path(&ti.def), Gen::mangle(&ti.def));
                match ti.kind {
                    Kind::Plain => ShimOut { params: vec![format!("{o}: *V_{mg}")], store: format!("{o}.* = to_{mg}($v.*);") },
                    Kind::Handle if *mutable || !ti.def.clone => ShimOut { params: vec![format!("{o}: *?*anyopaque")], store: format!("{o}.* = @constCast($v);") },
                    Kind::Handle => ShimOut { params: vec![format!("{o}: *?*anyopaque")], store: format!("{{ const {o}_p = alloc.create({zp}) catch @panic(\"out of memory\"); {o}_p.* = $v.*; {o}.* = {o}_p; }}") },
                    Kind::Enum => ShimOut { params: vec![format!("{o}: *i64")], store: format!("{o}.* = tag_of($v.*);") },
                }
            }
            Ty::Opt(inner) => {
                let x = self.out(g, inner, o, owned)?;
                let mut params = vec![format!("{o}_has: *bool")];
                params.extend(x.params);
                ShimOut { params, store: format!("if ($v) |w| {{ {o}_has.* = true; {} }} else {{ {o}_has.* = false; }}", x.store.replace("$v", "w")) }
            }
            _ => return None,
        })
    }

    fn call(&self, _g: &Gen, module: &[String], s: &Sig, self_ty: Option<&TypeInfo>, recv: Option<&str>, args: &[String]) -> String {
        // an expression of its own (a union's maker or read): $r the receiver, $T the type, $0 the
        // argument
        if let Some(e) = s.call.as_ref().and_then(|c| c.strip_prefix('=')) {
            return e.replace("$r", recv.unwrap_or("")).replace("$T", &self_ty.map(|ti| Self::path(&ti.def)).unwrap_or_default()).replace("$0", args.first().map_or("", String::as_str));
        }
        let args = args.join(", ");
        // an instance calls its generic
        let name = s.call.as_ref().unwrap_or(&s.name);
        match (recv, self_ty) {
            (Some(r), _) => format!("{r}.{name}({args})"),
            (None, Some(ti)) => format!("{}.{name}({args})", Self::path(&ti.def)),
            (None, None) => {
                let mut p = vec!["m".to_string()];
                p.extend(module.iter().cloned());
                p.push(name.clone());
                format!("{}({args})", p.join("."))
            }
        }
    }

    fn function(&self, sym: &str, params: &[String], pre: &[String], call: &str, post: &[String], store: Option<&str>, res: bool) -> String {
        let mut ps = params.to_vec();
        if res {
            ps.extend(["e: *?[*]u8".to_string(), "e_n: *usize".to_string()]);
        }
        let mut body = String::new();
        for l in pre {
            let _ = writeln!(body, "    {l}");
        }
        let fail = "|err| {\n        put_copy(u8, @errorName(err), e, e_n);\n        return false;\n    }";
        match (store, res) {
            (Some(st), true) => {
                let _ = writeln!(body, "    const v = {call} catch {fail};");
                for l in post {
                    let _ = writeln!(body, "    {l}");
                }
                let _ = writeln!(body, "    {}\n    return true;", st.replace("$v", "v"));
            }
            (None, true) => {
                let _ = writeln!(body, "    {call} catch {fail};");
                for l in post {
                    let _ = writeln!(body, "    {l}");
                }
                body.push_str("    return true;\n");
            }
            (Some(st), false) => {
                let _ = writeln!(body, "    const v = {call};");
                for l in post {
                    let _ = writeln!(body, "    {l}");
                }
                let _ = writeln!(body, "    {}", st.replace("$v", "v"));
            }
            (None, false) => {
                let _ = writeln!(body, "    {call};");
                for l in post {
                    let _ = writeln!(body, "    {l}");
                }
            }
        }
        format!("export fn {sym}({}) {} {{\n{body}}}\n\n", ps.join(", "), if res { "bool" } else { "void" })
    }

    fn type_glue(&self, g: &Gen, ti: &TypeInfo) -> String {
        let (zp, mg) = (Self::path(&ti.def), Gen::mangle(&ti.def));
        let mut out = String::new();
        match ti.kind {
            Kind::Plain => {
                let (mut fields, mut from, mut to) = (String::new(), String::new(), String::new());
                for (f, _, t) in ti.def.fields.clone().unwrap_or_default() {
                    match t {
                        Some(Ty::Prim(x)) => {
                            let _ = writeln!(fields, "    {f}: {},", odd_store(x));
                            // (an integer into the field's own width: a u3's checked)
                            let _ = write!(from, "{}", if matches!(x, "bool" | "f32" | "f64") { format!(".{f} = v.{f}, ") } else { format!(".{f} = @intCast(v.{f}), ") });
                            let _ = write!(to, ".{f} = v.{f}, ");
                        }
                        Some(Ty::Named(n)) => {
                            let o = &g.types[&n];
                            let omg = Gen::mangle(&o.def);
                            if o.kind == Kind::Enum {
                                let _ = writeln!(fields, "    {f}: i64,");
                                let _ = write!(from, ".{f} = of_tag(@FieldType({zp}, \"{}\"), v.{f}), ", unquoted(&f));
                                let _ = write!(to, ".{f} = tag_of(v.{f}), ");
                            } else {
                                let _ = writeln!(fields, "    {f}: V_{omg},");
                                let _ = write!(from, ".{f} = from_{omg}(v.{f}), ");
                                let _ = write!(to, ".{f} = to_{omg}(v.{f}), ");
                            }
                        }
                        _ => {}
                    }
                }
                let _ = write!(out, "const V_{mg} = extern struct {{\n{fields}}};\nfn from_{mg}(v: V_{mg}) {zp} {{\n    return .{{ {from}}};\n}}\nfn to_{mg}(v: {zp}) V_{mg} {{\n    return .{{ {to}}};\n}}\n\n");
            }
            Kind::Handle if self.opaques.contains(&ti.def.name) => {
                // Volt only borrows these: freeing is Zig's
                let _ = writeln!(out, "export fn {}(h: *anyopaque) void {{\n    _ = h;\n}}\n", g.sym(&[&mg, "drop"]));
            }
            Kind::Handle => {
                let drop = g.sym(&[&mg, "drop"]);
                let tracked = self.tracked.contains(&ti.def.name);
                let deinit = match (self.deinit.get(&ti.def.name), self.unions.get(&ti.def.name)) {
                    (Some(true), _) => "p.deinit(alloc);\n    ".to_string(),
                    (Some(false), _) => "p.deinit();\n    ".to_string(),
                    (None, Some((n, fs))) if !fs.is_empty() => {
                        let arms: String = fs.iter().map(|(f, a, opt)| {
                            let call = format!("deinit({})", if *a { "alloc" } else { "" });
                            if *opt { format!(".{f} => |*x| if (x.*) |*y| y.{call}, ") } else { format!(".{f} => |*x| x.{call}, ") }
                        }).collect();
                        format!("switch (p.*) {{ {arms}{}}}\n    ", if fs.len() < *n { "else => {}, " } else { "" })
                    }
                    _ => String::new(),
                };
                // (the payload Volt marked its own: freed)
                let deinit = if tracked { format!("vu_free({zp}, p);\n    {deinit}") } else { deinit };
                let _ = writeln!(out, "export fn {drop}(h: *anyopaque) void {{\n    const p: *{zp} = @ptrCast(@alignCast(h));\n    {deinit}alloc.destroy(p);\n}}\n");
                if ti.def.clone {
                    let cl = g.sym(&[&mg, "clone"]);
                    // (the payload Volt marked its own: copied, so each union frees its own)
                    let again = if tracked { format!("\n    vu_clone({zp}, p, q);") } else { String::new() };
                    let _ = writeln!(out, "export fn {cl}(h: *anyopaque) *anyopaque {{\n    const p: *{zp} = @ptrCast(@alignCast(h));\n    const q = alloc.create({zp}) catch @panic(\"out of memory\");\n    q.* = p.*;{again}\n    return q;\n}}\n");
                }
            }
            Kind::Enum => {}
        }
        out
    }

    fn volt_glue(&self, g: &Gen) -> String {
        format!("    // the shim's allocator: op 0 gives n bytes, 1 resizes p's old bytes to n (it may move them), 2 frees p's old bytes\n    export fn volt_zig_{}_mem(op: u8, p: u8*, old: usize, n: usize) -> u8* {{\n        val a: std::mem::default_allocator = {{}};\n        var out: u8* = null;\n        if (op == 0) {{\n            out = a.malloc<u8>(n) catch |e| null;\n        }} else if (op == 1) {{\n            out = a.realloc<u8>(p, old, n) catch |e| null;\n        }} else {{\n            a.free<u8>(p, old);\n        }}\n        return out;\n    }}\n", g.alias)
    }

    fn prelude(&self, g: &Gen) -> String {
        let free = |what: &str| format!("volt_zig_{}_free_{what}", g.alias);
        let mut s = String::from("// the glue between a Volt program and this file, written by bolt import (use zig)\nconst std = @import(\"std\");\nconst m = @import(\"user\");\n// (the file's export fns are in the library too: C symbols an extern fn may name)\ncomptime {\n    _ = m;\n}\n\n");
        s.push_str("// an enum's value as it crosses: an i64, a u64 past one as its bits\nfn tag_of(v: anytype) i64 {\n    const n = @intFromEnum(v);\n    if (@typeInfo(@TypeOf(n)).int.signedness == .signed) return @intCast(n);\n    return @bitCast(@as(u64, @intCast(n)));\n}\nfn of_tag(comptime E: type, x: i64) E {\n    if (@typeInfo(std.meta.Tag(E)).int.signedness == .signed) return @enumFromInt(x);\n    return @enumFromInt(@as(u64, @bitCast(x)));\n}\n\n");
        // Volt's allocator, as Zig's: the program's default_allocator (volt_glue), for blocks aligned
        // to at most 16 bytes, which it gives; resized in place only to the same size (its free
        // checks the size, so a block's size changes only through remap, which may move it)
        // ponytail: alignments above 16 get null (out of memory); over-allocate if a file needs them
        let mem = format!("volt_zig_{}_mem", g.alias);
        let _ = write!(s, "// the program's allocator (Volt's): what this file and the shim allocate comes from it\nextern fn {mem}(op: u8, p: ?[*]u8, old: usize, n: usize) ?[*]u8;\nfn va_alloc(_: *anyopaque, n: usize, a: std.mem.Alignment, _: usize) ?[*]u8 {{\n    return if (a.toByteUnits() > 16) null else {mem}(0, null, 0, n);\n}}\nfn va_resize(_: *anyopaque, b: []u8, _: std.mem.Alignment, n: usize, _: usize) bool {{\n    return n == b.len;\n}}\nfn va_remap(_: *anyopaque, b: []u8, _: std.mem.Alignment, n: usize, _: usize) ?[*]u8 {{\n    return {mem}(1, b.ptr, b.len, n);\n}}\nfn va_free(_: *anyopaque, b: []u8, _: std.mem.Alignment, _: usize) void {{\n    _ = {mem}(2, b.ptr, b.len, 0);\n}}\nvar va_ctx: u8 = 0;\nconst alloc = std.mem.Allocator{{ .ptr = &va_ctx, .vtable = &.{{ .alloc = va_alloc, .resize = va_resize, .remap = va_remap, .free = va_free }} }};\n\n");
        s.push_str("const VoltStr = extern struct { p: ?[*]const u8, n: usize };\nconst VoltOwnedStr = extern struct { p: ?[*]u8, n: usize };\n\n");
        s.push_str("fn s(p: ?[*]const u8, n: usize) []const u8 {\n    return if (p) |q| q[0..n] else \"\";\n}\n");
        s.push_str("fn sl(comptime T: type, p: ?[*]const T, n: usize) []const T {\n    return if (p) |q| q[0..n] else &[_]T{};\n}\n");
        s.push_str("fn slm(comptime T: type, p: ?[*]T, n: usize) []T {\n    return if (p) |q| q[0..n] else @as([*]T, undefined)[0..0];\n}\n");
        s.push_str("// text Volt gets a copy of\nfn own_str(x: []const u8) VoltOwnedStr {\n    const d = alloc.dupe(u8, x) catch @panic(\"out of memory\");\n    return .{ .p = d.ptr, .n = d.len };\n}\n");
        s.push_str("fn strs(p: ?[*]const VoltStr, n: usize) [][]const u8 {\n    const out = alloc.alloc([]const u8, n) catch @panic(\"out of memory\");\n    for (sl(VoltStr, p, n), 0..) |x, i| out[i] = s(x.p, x.n);\n    return out;\n}\n");
        s.push_str("// a slice made with alloc: handed over as it is\nfn put_owned(comptime T: type, v: []const T, p: *?[*]T, n: *usize) void {\n    p.* = @constCast(v.ptr);\n    n.* = v.len;\n}\n");
        s.push_str("// a slice someone else owns: a copy made with alloc\nfn put_copy(comptime T: type, v: []const T, p: *?[*]T, n: *usize) void {\n    const d = alloc.dupe(T, v) catch @panic(\"out of memory\");\n    p.* = d.ptr;\n    n.* = d.len;\n}\n\n");
        s.push_str("// the unions Volt made or set (by handle address), with the field (from 1) whose payload Volt\n// copied or moved in: their drop, or the next set, frees that one's; a union Zig made isn't here\nvar vu_tab: std.AutoHashMapUnmanaged(usize, u16) = .empty;\nvar vu_lock: std.atomic.Mutex = .unlocked;\nthreadlocal var vu_pending: u16 = 0;\nfn vu_put(p: usize, i: u16) void {\n    while (!vu_lock.tryLock()) {}\n    defer vu_lock.unlock();\n    vu_tab.put(alloc, p, i) catch @panic(\"out of memory\");\n}\nfn vu_take(p: usize) u16 {\n    while (!vu_lock.tryLock()) {}\n    defer vu_lock.unlock();\n    const i = if (vu_tab.fetchRemove(p)) |kv| kv.value else 0;\n    if (vu_tab.count() == 0) vu_tab.clearAndFree(alloc);\n    return i;\n}\nfn vu_get(p: usize) u16 {\n    while (!vu_lock.tryLock()) {}\n    defer vu_lock.unlock();\n    return vu_tab.get(p) orelse 0;\n}\n// a maker's union, field i its payload: the shim's box for it becomes the owner (vu_adopt)\nfn vu_pend(i: u16, v: anytype) @TypeOf(v) {\n    vu_pending = i;\n    return v;\n}\nfn vu_adopt(p: anytype) void {\n    const i = vu_pending;\n    vu_pending = 0;\n    if (i != 0) vu_put(@intFromPtr(p), i);\n}\n// moved to Zig: what Volt owned in it is Zig's now\nfn vu_forget(p: anytype) void {\n    _ = vu_take(@intFromPtr(p));\n}\n// a copy of a payload Volt lent: text, a slice, what a pointer points at\nfn vu_copy(v: anytype) @TypeOf(v) {\n    switch (@typeInfo(@TypeOf(v))) {\n        .optional => return if (v) |x| vu_copy(x) else null,\n        .pointer => |q| switch (q.size) {\n            .slice => return if (v.len == 0) v else alloc.dupe(q.child, v) catch @panic(\"out of memory\"),\n            .one => {\n                const c = alloc.create(q.child) catch @panic(\"out of memory\");\n                c.* = v.*;\n                return c;\n            },\n            else => return v,\n        },\n        else => return v,\n    }\n}\n// the marked field's payload freed: a copy, or one with a deinit\nfn vu_free(comptime T: type, p: *T) void {\n    const i = vu_take(@intFromPtr(p));\n    if (i == 0) return;\n    const u = @typeInfo(T).@\"union\";\n    inline for (u.field_names, u.field_types, 1..) |name, ty, k| {\n        if (k == i) vu_drop(ty, &@field(p.*, name));\n    }\n}\nfn vu_drop(comptime F: type, x: *F) void {\n    switch (@typeInfo(F)) {\n        .optional => |o| if (x.*) |*y| vu_drop(o.child, y),\n        .pointer => |q| switch (q.size) {\n            .slice => if (x.*.len != 0) alloc.free(x.*),\n            .one => alloc.destroy(x.*),\n            else => {},\n        },\n        .@\"struct\", .@\"union\", .@\"enum\" => if (@hasDecl(F, \"deinit\")) {\n            if (@typeInfo(@TypeOf(F.deinit)).@\"fn\".param_types.len == 2) x.deinit(alloc) else x.deinit();\n        },\n        else => {},\n    }\n}\n// a set: the payload Volt marked before freed, the new field marked\nfn vu_set(comptime T: type, p: *T, i: u16, v: T) void {\n    vu_free(T, p);\n    p.* = v;\n    vu_put(@intFromPtr(p), i);\n}\n// a clone of a marked union: its payload copied, the clone marked\nfn vu_clone(comptime T: type, p: *T, q: *T) void {\n    const i = vu_get(@intFromPtr(p));\n    if (i == 0) return;\n    const u = @typeInfo(T).@\"union\";\n    inline for (u.field_names, 1..) |name, k| {\n        if (k == i) @field(q.*, name) = vu_copy(@field(p.*, name));\n    }\n    vu_put(@intFromPtr(q), i);\n}\n\n");
        let _ = writeln!(s, "export fn {}(p: ?[*]u8, n: usize) void {{\n    if (p) |q| alloc.free(q[0..n]);\n}}\n", free("bytes"));
        for x in &g.vec_elems {
            let _ = writeln!(s, "export fn {}(p: ?[*]{x}, n: usize) void {{\n    if (p) |q| alloc.free(q[0..n]);\n}}\n", free(&format!("{x}s")));
        }
        if g.strs {
            let _ = writeln!(s, "export fn {}(p: ?[*]VoltOwnedStr, n: usize) void {{\n    if (p) |q| {{\n        for (q[0..n]) |x| if (x.p) |b| alloc.free(b[0..x.n]);\n        alloc.free(q[0..n]);\n    }}\n}}\n", free("strs"));
        }
        let mut ptrs = false;
        for n in &g.elem_types {
            let Some(ti) = g.types.get(n) else { continue };
            match ti.kind {
                Kind::Plain => {
                    let mg = Gen::mangle(&ti.def);
                    let _ = writeln!(s, "export fn {}(p: ?[*]V_{mg}, n: usize) void {{\n    if (p) |q| alloc.free(q[0..n]);\n}}\n", free(&format!("{mg}s")));
                }
                Kind::Handle => ptrs = true,
                Kind::Enum => {}
            }
        }
        if ptrs {
            let _ = writeln!(s, "export fn {}(p: ?[*]?*anyopaque, n: usize) void {{\n    if (p) |q| alloc.free(q[0..n]);\n}}\n", free("ptrs"));
        }
        s
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn ty(s: &str) -> Option<Ty> {
        parse_ty(&lex(s), Env { owner: Some("Shape"), ..Env::default() })
    }

    #[test]
    fn import_zig_types() {
        assert_eq!(ty("[]const u8"), Some(Ty::Str));
        assert_eq!(ty("[]u8"), Some(Ty::Slice(Box::new(Ty::Prim("u8")), true)));
        assert_eq!(ty("[]const f64"), Some(Ty::Slice(Box::new(Ty::Prim("f64")), false)));
        assert_eq!(ty("[]const []const u8"), Some(Ty::Slice(Box::new(Ty::Str), false)));
        assert_eq!(ty("?u32"), Some(Ty::Opt(Box::new(Ty::Prim("u32")))));
        assert_eq!(ty("!i64"), Some(Ty::Res(Box::new(Ty::Prim("i64")))));
        assert_eq!(ty("ParseError!i64"), Some(Ty::Res(Box::new(Ty::Prim("i64")))));
        assert_eq!(ty("std.mem.Allocator"), Some(Ty::Alloc));
        assert_eq!(ty("*const Shape"), Some(Ty::Ref(Box::new(Ty::SelfTy), false)));
        assert_eq!(ty("*Self"), Some(Ty::Ref(Box::new(Ty::SelfTy), true)));
        assert_eq!(ty("@This()"), Some(Ty::SelfTy));
        assert_eq!(ty("shapes.Point"), Some(Ty::Named("Point".into())));
        assert_eq!(ty("void"), Some(Ty::Unit));
        assert_eq!(ty("c_int"), Some(Ty::Prim("i32")));
        assert_eq!(ty("[4]u8"), Some(Ty::Array(Box::new(Ty::Prim("u8")), 4)));
        assert_eq!(ty("*i32"), Some(Ty::Ref(Box::new(Ty::Prim("i32")), true)));
        assert_eq!(ty("[]const shapes.Point"), Some(Ty::Slice(Box::new(Ty::Named("Point".into())), false)));
        assert_eq!(ty("[4][]const u8"), None);
        assert_eq!(ty("[*:0]const u8"), Some(Ty::String));
        assert_eq!(ty("[*]const i32"), Some(Ty::Ptr(Box::new(Ty::Prim("i32")), false)));
        assert_eq!(ty("[*c]u8"), Some(Ty::Ptr(Box::new(Ty::Prim("u8")), true)));
        assert_eq!(ty("@Vector(4, f32)"), Some(Ty::Array(Box::new(Ty::Prim("f32")), 4)));
        assert_eq!(ty("struct { i32, f64 }"), Some(Ty::Tuple(vec![(String::new(), Ty::Prim("i32")), (String::new(), Ty::Prim("f64"))])));
        assert_eq!(ty("struct { x: i32, y: i32 }"), None);
        assert_eq!(ty("std.ArrayList(i32)"), Some(Ty::Vec(Box::new(Ty::Prim("i32")))));
        assert_eq!(ty("*std.ArrayList(u8)"), Some(Ty::Ref(Box::new(Ty::Vec(Box::new(Ty::Prim("u8")))), true)));
        assert_eq!(ty("std.AutoHashMap(u32, f64)"), Some(Ty::Map(Box::new(Ty::Prim("u32")), Box::new(Ty::Prim("f64")))));
        assert_eq!(ty("*const std.StringHashMap(usize)"), Some(Ty::Ref(Box::new(Ty::Map(Box::new(Ty::String), Box::new(Ty::Prim("usize")))), false)));
        assert_eq!(ty("std.ArrayList([]const u8)"), None);
        assert_eq!(ty("*const fn (x: i32, []const u8) bool"), Some(Ty::Fn(vec![Ty::Prim("i32"), Ty::Str], Box::new(Ty::Prim("bool")), FnPass::Ref, false)));
        assert_eq!(ty("*const fn (i32) callconv(.c) void"), None);
        assert_eq!(ty("type"), None);
    }

    #[test]
    fn import_zig_walk() {
        let src = "const std = @import(\"std\");\npub const Point = struct {\n    x: f64,\n    y: f64 = 0,\n    pub fn norm(self: Point) f64 { return self.x; }\n    pub fn scale(self: *Point, k: f64) void { self.x *= k; }\n};\npub const Color = enum(u8) { red, green = 5, blue, pub fn name(self: Color) []const u8 { return @tagName(self); } };\npub const util = struct { pub fn twice(x: i32) i32 { return x * 2; } };\npub fn add(a: i32, b: i32) i32 { return a + b; }\nfn hidden() void {}\npub const LIMIT = 10;\npub const Mode = enum(u16) { read = 1 << 2, write, all = 4 * 1024 };\npub const Odd = enum(u8) { a = LIMIT + 1, b };\ntest \"x\" { }\n";
        let dir = std::env::temp_dir().join(format!("volt-zig-walk-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let f = dir.join("m.zig");
        std::fs::write(&f, src).unwrap();
        let mut w = Walker::default();
        w.file(&f);
        let m = w.model();
        let _ = std::fs::remove_dir_all(&dir);
        let types: Vec<&str> = m.types.iter().map(|t| t.name.as_str()).collect();
        assert_eq!(types, ["Point", "Color", "Mode"]);
        assert_eq!(m.types[1].variants, Some(vec![("red".into(), 0), ("green".into(), 5), ("blue".into(), 6)]));
        // a value that's an expression is worked out, or its enum is left out, saying so
        assert_eq!(m.types[2].variants, Some(vec![("read".into(), 4), ("write".into(), 5), ("all".into(), 4096)]));
        assert_eq!(m.left_out, ["Odd (an enum whose a has a value bolt can't work out)"]);
        let fns: Vec<String> = m.fns.iter().map(|(p, s)| format!("{}{}", p.iter().map(|x| format!("{x}.")).collect::<String>(), s.name)).collect();
        assert_eq!(fns, ["util.twice", "add"]);
        assert_eq!(m.methods["Point"].iter().map(|s| (s.name.as_str(), s.recv)).collect::<Vec<_>>(), [("norm", Recv::Value), ("scale", Recv::Mut)]);
        assert_eq!(m.methods["Color"][0].ret, Some(Ty::Str));
        assert_eq!(m.consts, [(vec![], "LIMIT".to_string(), "i64".to_string(), "10".to_string())]);
    }

    #[test]
    fn import_zig_left_out() {
        let src = "pub const Flags = packed struct(u8) { a: bool = false, b: u3, c: i7 };\npub const U = union { a: i32, b: f32 };\npub const S = union(enum) { a: i32, none, pub fn f(self: S) i32 { return 0; } };\npub const Ctx = opaque {};\npub extern fn c_side(x: i32) i32;\npub extern \"c\" fn c_ctx(c: ?*Ctx) *const Ctx;\npub extern \"c\" fn c_len(s: []const u8) usize;\npub extern fn c_naked() callconv(.naked) void;\npub extern fn z_auto(x: i32) callconv(.auto) i32;\npub extern fn c_std(x: i32) callconv(.stdcall) i32;\npub fn ok() void {}\n";
        let dir = std::env::temp_dir().join(format!("volt-zig-left-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let f = dir.join("m.zig");
        std::fs::write(&f, src).unwrap();
        let mut w = Walker::default();
        w.file(&f);
        let _ = std::fs::remove_dir_all(&dir);
        let m = w.model();
        assert_eq!(m.types.iter().map(|t| t.name.as_str()).collect::<Vec<_>>(), ["Flags", "U", "S_tag", "S", "Ctx"]);
        // (a packed struct's u3 and i7 are Volt's own)
        assert_eq!(m.types[0].fields.as_ref().unwrap().iter().map(|f| f.2.clone()).collect::<Vec<_>>(), [Some(Ty::Prim("bool")), Some(Ty::Prim("u3")), Some(Ty::Prim("i7"))]);
        assert_eq!(m.types[2].variants, Some(vec![("a".into(), 0), ("none".into(), 1)]));
        assert!(!m.types[4].clone && m.types[4].opaque);
        let names = |t: &str| m.methods[t].iter().map(|s| s.name.clone()).collect::<Vec<_>>();
        assert_eq!(names("U"), ["a", "a", "set_a", "b", "b", "set_b"]);
        assert_eq!(names("S"), ["a", "as_a", "none", "tag", "f"]);
        // (a platform's convention: through the shim)
        assert_eq!(m.fns.iter().map(|f| f.1.name.as_str()).collect::<Vec<_>>(), ["ok", "c_ctx", "c_std"]);
        assert_eq!(m.externs, [(vec![], "// Zig: pub extern fn c_side(x: i32) i32\nextern \"C\" fn c_side(x: i32) -> i32;\n".to_string())]);
        assert_eq!(m.left_out, ["c_naked (an extern fn with a calling convention a call can't use)", "z_auto (an extern fn with Zig's own calling convention: nothing can export one for it to link)", "c_len (an extern fn with a parameter of a type C doesn't have)"]);
        assert_eq!(odd_exact("u24"), Some("u24"));
        assert_eq!((odd_store("u24"), odd_store("i100"), odd_store("u32")), ("u32", "i128", "u32"));
        assert_eq!((odd_exact("u0"), odd_exact("u32"), odd_exact("u07")), (None, None, None));
        assert_eq!(ty("c_longlong"), Some(Ty::Prim("i64")));
        assert_eq!(ty("c_long"), Some(Ty::Prim(if cfg!(windows) { "i32" } else { "i64" })));
        assert_eq!((odd_store("i1"), odd_store("u65")), ("i8", "u128"));
        assert_eq!(odd_exact("u129"), None);
    }

    #[test]
    fn import_zig_union_payloads() {
        // a payload Volt would only lend (text, a slice, a pointer): makers and setters copy it (not
        // a pointer to an opaque type), marking the union its owner; one that frees what it holds:
        // reads lend it, a bare union's maker and setter mark it (the drop frees the field Volt
        // set), and a union holding one can't be copied; a variadic extern is left out
        let src = "pub const Ctx = opaque {};\npub const Holder = struct { x: i32, pub fn deinit(self: *Holder) void { _ = self; } };\npub const N = union(enum) { name: []const u8, p: *Ctx, n: i32 };\npub const B = union { s: []const u8, h: Holder };\npub const T = union(enum) { h: Holder, none };\npub extern \"c\" fn c_var(a: i32, ...) i32;\n";
        let dir = std::env::temp_dir().join(format!("volt-zig-union-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let f = dir.join("m.zig");
        std::fs::write(&f, src).unwrap();
        let mut w = Walker::default();
        w.file(&f);
        let _ = std::fs::remove_dir_all(&dir);
        let m = w.model();
        let names = |t: &str| m.methods[t].iter().map(|s| s.name.clone()).collect::<Vec<_>>();
        assert_eq!(names("N"), ["name", "as_name", "as_p", "n", "as_n", "tag"]);
        assert_eq!(names("B"), ["s", "s", "set_s", "h", "h", "set_h"]);
        let b = &m.methods["B"];
        assert_eq!(b[2].call.as_deref(), Some("=vu_set($T, $r, 1, @unionInit($T, \"s\", vu_copy($0)))"));
        assert_eq!((b[4].ret.clone(), b[4].call.as_deref()), (Some(Ty::Ref(Box::new(Ty::Named("Holder".into())), true)), Some("=&$r.h")));
        assert!(m.types.iter().find(|t| t.name == "B").is_some_and(|t| !t.clone && t.opaque));
        assert_eq!(names("T"), ["h", "as_h", "none", "tag"]);
        let as_h = m.methods["T"].iter().find(|s| s.name == "as_h").unwrap();
        assert_eq!(as_h.ret, Some(Ty::Opt(Box::new(Ty::Ref(Box::new(Ty::Named("Holder".into())), true)))));
        let t = m.types.iter().find(|t| t.name == "T").unwrap();
        assert!(!t.clone && t.opaque);
        for why in ["N::p (its pointer payload is to a value Volt can't copy)", "c_var (an extern fn with a variadic parameter (...))"] {
            assert!(m.left_out.iter().any(|l| l == why), "{why}: {:?}", m.left_out);
        }
    }
}
