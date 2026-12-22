// bolt import: the other side of `use LANG { "..." } as NAME;` in Volt source. voltc runs
//
//     bolt import LANG --as NAME --from DIR --out OUT [--release] -- ARGS...
//
// (DIR: the importing file's directory, which relative ARGS start from) and reads what it writes:
// OUT/import.volt, the Volt declarations of namespace NAME, whose bodies call the glue, and
// OUT/import.flags, what a program using them links, one flag a line. The glue is generated from
// the other language's own declarations, so nothing there needs marking up for Volt. Nothing is
// redone while the sources are as they were.
use std::cell::RefCell;
use std::collections::{BTreeMap, BTreeSet};
use std::fmt::Write;
use std::path::{Path, PathBuf};

mod dotnet;
mod glue;
mod go;
mod java;
mod js;
mod kotlin;
mod python;
mod rust;
mod swift;
mod zig;

/// one import, as voltc asked for it
pub struct Req {
    pub lang: String,
    pub alias: String,
    pub from: PathBuf,
    pub out: PathBuf,
    pub release: bool,
    pub args: Vec<String>,
}

/// what an import gives voltc
pub struct Made {
    pub volt: String,
    pub flags: Vec<String>,
    /// the files it was made from: what voltc's output is rebuilt for (OUT/import.deps)
    pub deps: Vec<PathBuf>,
}

/// bolt import's entry: the exit code
pub fn main(argv: &[String]) -> i32 {
    match parse(argv).and_then(|r| run(&r)) {
        Ok(()) => 0,
        Err(e) => {
            eprintln!("{e}");
            1
        }
    }
}

fn parse(argv: &[String]) -> Result<Req, String> {
    let usage = "usage: bolt import LANG --as NAME --from DIR --out DIR [--release] -- ARGS...";
    let mut it = argv.iter();
    let lang = it.next().ok_or(usage)?.clone();
    let (mut alias, mut from, mut out, mut release, mut args) = (None, None, None, false, Vec::new());
    while let Some(a) = it.next() {
        match a.as_str() {
            "--as" => alias = it.next().cloned(),
            "--from" => from = it.next().map(PathBuf::from),
            "--out" => out = it.next().map(PathBuf::from),
            "--release" => release = true,
            "--" => {
                args.extend(it.by_ref().cloned());
            }
            _ => return Err(usage.into()),
        }
    }
    Ok(Req { lang, alias: alias.ok_or(usage)?, from: from.unwrap_or_else(|| ".".into()), out: out.ok_or(usage)?, release, args })
}

fn run(r: &Req) -> Result<(), String> {
    std::fs::create_dir_all(&r.out).map_err(|e| format!("can't make {}: {e}", r.out.display()))?;
    match r.lang.as_str() {
        "rust" => rust::import(r),
        "zig" => zig::import(r),
        "swift" => swift::import(r),
        "kotlin" => kotlin::import(r),
        "go" => go::import(r),
        "go-link" => go::link(r),
        "java" => java::import(r),
        "dotnet" => dotnet::import(r),
        "python" => python::import(r),
        "js" => js::import(r),
        other => Err(format!("there's no `use {other}`: the languages Volt imports are c (use {{ \"x.h\" }}), cpp, rust, zig, swift, kotlin, go, java, dotnet, python and js")),
    }
}

/// std::fs::canonicalize without Windows' \\?\ prefix, which go, javac, node and the C compilers
/// don't take (a \\?\UNC\ path keeps it)
pub fn canonicalize(p: impl AsRef<Path>) -> std::io::Result<PathBuf> {
    let c = std::fs::canonicalize(p)?;
    match c.to_str().and_then(|s| s.strip_prefix(r"\\?\")) {
        Some(rest) if !rest.starts_with("UNC\\") => Ok(PathBuf::from(rest)),
        _ => Ok(c),
    }
}

/// an argument's path: as it is when absolute, else from the importing file's directory
pub fn arg_path(r: &Req, a: &str) -> PathBuf {
    let p = Path::new(a);
    let p = if p.is_absolute() { p.to_path_buf() } else { r.from.join(p) };
    canonicalize(&p).unwrap_or(p)
}

/// what the sources are now (each file's path, size and modification time, plus `extra`): an import
/// is redone when this changes
pub fn stamp(files: &[PathBuf], extra: &str) -> String {
    let mut s = format!("bolt {} {extra}\n", env!("CARGO_PKG_VERSION"));
    // bolt itself: a new bolt may write the glue differently
    let me = std::env::current_exe().ok();
    for f in me.iter().chain(files) {
        let m = std::fs::metadata(f).ok();
        let t = m.as_ref().and_then(|m| m.modified().ok()).and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok()).map_or(0, |d| d.as_nanos());
        s.push_str(&format!("{} {} {t}\n", f.display(), m.map_or(0, |m| m.len())));
    }
    s
}

/// whether OUT has this import's results for sources stamped `st`
pub fn fresh(r: &Req, st: &str) -> bool {
    std::fs::read_to_string(r.out.join("stamp")).is_ok_and(|s| s == st)
        && ["import.volt", "import.flags", "import.deps"].iter().all(|f| r.out.join(f).is_file())
        // the library the flags start with: gone when its target directory was cleaned
        && std::fs::read_to_string(r.out.join("import.flags")).is_ok_and(|f| f.lines().next().is_some_and(|l| !Path::new(l).is_absolute() || Path::new(l).is_file()))
}

/// writes the results, then the stamp that says they're current
pub fn save(r: &Req, m: &Made, st: &str) -> Result<(), String> {
    crate::build::write_if_changed(&r.out.join("import.volt"), &m.volt)?;
    crate::build::write_if_changed(&r.out.join("import.flags"), &(m.flags.join("\n") + "\n"))?;
    let deps: Vec<String> = m.deps.iter().filter(|d| d.exists()).map(|d| d.display().to_string()).collect();
    crate::build::write_if_changed(&r.out.join("import.deps"), &(deps.join("\n") + "\n"))?;
    crate::build::write_if_changed(&r.out.join("stamp"), st)
}

/// a name as Volt can write it: a letter past ASCII is its code (`größe` is `gr_u00f6_u00dfe`), any
/// other character a name can't have is `_`, and a Volt keyword gets a `_` after it (`match` is
/// `match_`; so do the hooks delete and copy, for a method)
pub fn volt_name(n: &str) -> String {
    const KEYWORDS: &[&str] = &[
        "var", "val", "static", "public", "internal", "attach", "struct", "enum", "fn", "error", "trait", "comptime", "async", "await", "suspend", "resume", "extern", "export",
        "namespace", "use", "as", "this", "move", "copy", "if", "else", "for", "in", "while", "loop", "break", "continue", "return", "match", "default", "try", "catch", "defer",
        "errdefer", "true", "false", "null", "delete", "type",
    ];
    // (Zig's @"a name", Kotlin's and Swift's `a name`)
    let n = n.strip_prefix("@\"").and_then(|n| n.strip_suffix('"')).unwrap_or(n).trim_matches('`');
    if KEYWORDS.contains(&n) {
        return format!("{n}_");
    }
    let mut out = String::new();
    for c in n.chars() {
        if c.is_ascii_alphanumeric() || c == '_' {
            out.push(c);
        } else if c.is_ascii() {
            out.push('_');
        } else {
            let _ = write!(out, "_u{:04x}", c as u32);
        }
    }
    if out.starts_with(|c: char| c.is_ascii_digit()) { format!("_{out}") } else { out }
}

/// a JavaScript or Kotlin string literal's Volt text, of the characters between its quotes (template:
/// JavaScript's `...`); None when it's a template with a ${...} in it, or names half a character (a
/// lone surrogate)
pub fn volt_text(s: &str, template: bool) -> Option<String> {
    let (mut units, mut c) = (Vec::new(), s.chars().peekable());
    let put = |units: &mut Vec<u16>, x: char| units.extend(x.encode_utf16(&mut [0; 2]).iter());
    while let Some(x) = c.next() {
        if template && x == '$' && c.peek() == Some(&'{') {
            return None;
        }
        if x != '\\' {
            put(&mut units, x);
            continue;
        }
        let hex = |c: &mut std::iter::Peekable<std::str::Chars>, n: usize| u32::from_str_radix(&c.take(n).collect::<String>(), 16).ok();
        match c.next()? {
            'n' => units.push(10),
            't' => units.push(9),
            'r' => units.push(13),
            'b' => units.push(8),
            'v' => units.push(11),
            'f' => units.push(12),
            '0' if !c.peek().is_some_and(char::is_ascii_digit) => units.push(0),
            'x' => units.push(hex(&mut c, 2)? as u16),
            'u' if c.peek() == Some(&'{') => {
                c.next();
                let code: String = c.by_ref().take_while(|x| *x != '}').collect();
                put(&mut units, char::from_u32(u32::from_str_radix(&code, 16).ok()?)?);
            }
            'u' => units.push(hex(&mut c, 4)? as u16),
            '\n' => {}
            x if x.is_ascii_digit() => return None,
            x => put(&mut units, x),
        }
    }
    let mut out = String::from("\"");
    for x in String::from_utf16(&units).ok()?.chars() {
        match x {
            '"' | '\\' => out.extend(['\\', x]),
            '\n' => out.push_str("\\n"),
            '\t' => out.push_str("\\t"),
            '\r' => out.push_str("\\r"),
            x if x < ' ' || x == '\u{7f}' => out.push_str(&format!("\\x{:02x}", x as u32)),
            x => out.push(x),
        }
    }
    Some(out + "\"")
}

/// the Volt names of types known by their full names (geo/Point, a package's; sep is what's between
/// its parts): the name alone (simple), or with enough of its package's parts before it to be its
/// own when another has the name (geo_Point; the one in the shortest package keeps it) or it's one
/// of the glue's own (taken)
pub fn type_names(fulls: &[&str], sep: char, simple: impl Fn(&str) -> String, taken: &[&str]) -> BTreeMap<String, String> {
    let mut order = fulls.to_vec();
    order.sort_by_key(|f| (f.matches(sep).count(), f.to_string()));
    let mut used: BTreeSet<String> = taken.iter().map(|t| t.to_string()).collect();
    let mut out = BTreeMap::new();
    for f in order {
        let mut name = volt_name(&simple(f));
        let mut parts = f.rsplit(sep).skip(1);
        while used.contains(&name) {
            name = match parts.next() {
                Some(p) => format!("{}_{name}", volt_name(p)),
                None => format!("{name}_"),
            };
        }
        used.insert(name.clone());
        out.insert(f.to_string(), name);
    }
    out
}

/// fails when lang's tool can't be run at all, saying how to get it (before a build of the glue whose
/// message would be the glue's)
pub fn runs(lang: &str, tool: &str, arg: &str, get: &str) -> Result<(), String> {
    std::process::Command::new(tool).arg(arg).output().map(|_| ()).map_err(|e| format!("use {lang}: can't run {tool}: {e} ({get})"))
}

/// a build of an import's glue that failed: what the compiler said, and the parts of the glue it
/// rejects (glue::blame)
pub struct Rejected {
    pub errors: String,
    pub parts: Vec<(String, String)>,
}

impl From<String> for Rejected {
    fn from(errors: String) -> Rejected {
        Rejected { errors, parts: Vec::new() }
    }
}

/// Builds an import's glue with these instances. What the compiler rejects of the glue itself is
/// left out, saying so, and the rest is built: one member bolt reads wrongly doesn't keep the
/// others out. What it rejects of an instance's is with_instances' to leave out. `barred` is what's
/// known to be rejected (none: not looked at yet); `build` builds without those.
pub fn build_glue(barred: &RefCell<Option<BTreeMap<String, String>>>, lines: &[String], build: impl Fn(&[String], &BTreeMap<String, String>) -> Result<(String, String), Rejected>) -> Result<(String, String), String> {
    let known = barred.borrow().clone();
    let mut out = known.clone().unwrap_or_default();
    let first = match build(lines, &out) {
        Ok(x) => return Ok(x),
        Err(e) if known.is_some() => return Err(e.errors),
        Err(e) => e,
    };
    let errors = first.errors.clone();
    let mut last = if lines.is_empty() { Err(first) } else { build(&[], &out) };
    while let Err(e) = last {
        let n = out.len();
        out.extend(e.parts);
        if out.len() == n {
            // (what's left is why; the errors before it were the glue's, and left out)
            return Err(if lines.is_empty() { e.errors } else { errors });
        }
        last = build(&[], &out);
    }
    let same = known.unwrap_or_default().len() == out.len();
    *barred.borrow_mut() = Some(out.clone());
    match last {
        Ok(x) if lines.is_empty() => Ok(x),
        _ if same => Err(errors),
        _ => build(lines, &out).map_err(|e| e.errors),
    }
}

/// builds an import with the instances of its generics programs asked for (OUT/instances: voltc
/// appends a line per instance it needs). Those the compiler rejected (OUT/instances.failed: a
/// line, or a line and ::method for one method of a type's instance, then the compiler's reason)
/// stay out until the import's own inputs change (own_st); then they're tried again. `build` builds
/// with these lines, leaving out these methods, giving the Volt side and the build's messages;
/// `methods` names the methods of a line's type instance; `fail` words a failed build
pub fn with_instances(r: &Req, own_st: &str, build: impl Fn(&[String], &BTreeMap<String, String>) -> Result<(String, String), String>, methods: impl Fn(&str, &BTreeMap<String, String>) -> Vec<String>, fail: impl Fn(String) -> String) -> Result<(String, String), String> {
    let mut wanted: Vec<String> = std::fs::read_to_string(r.out.join("instances")).unwrap_or_default().lines().filter(|l| !l.trim().is_empty()).map(String::from).collect();
    let failed_file = r.out.join("instances.failed");
    let old_failed = std::fs::read_to_string(&failed_file).unwrap_or_default();
    let mut failed = format!("# {}\n", own_st.replace('\n', " "));
    let mut skip: BTreeMap<String, String> = BTreeMap::new();
    if old_failed.lines().next() == failed.lines().next() {
        for l in old_failed.lines().skip(1) {
            // line\twhy, or line\t::method\twhy (the line's own fields are tab-separated too)
            match l.split_once("\t::") {
                Some((line, rest)) => {
                    let (method, why) = rest.split_once('\t').unwrap_or((rest, ""));
                    skip.insert(format!("{line}::{method}"), why.to_string());
                }
                None => {
                    let line = l.rsplit_once('\t').map_or(l, |x| x.0);
                    wanted.retain(|w| w != line);
                }
            }
            if !failed.lines().any(|x| x == l) {
                let _ = writeln!(failed, "{l}");
            }
        }
    } else {
        for l in old_failed.lines().skip(1) {
            let line = l.split_once("\t::").map_or_else(|| l.rsplit_once('\t').map_or(l, |x| x.0), |x| x.0).to_string();
            if !line.is_empty() && !wanted.contains(&line) {
                wanted.push(line);
            }
        }
    }
    match build(&wanted, &skip) {
        Ok(x) => {
            crate::build::write_if_changed(&failed_file, &failed)?;
            Ok(x)
        }
        Err(e) if wanted.is_empty() => Err(fail(e)),
        Err(_) => {
            // an instance the compiler rejects (types that don't meet a bound) is left out, with its
            // reason (voltc reports it at the call); of a type's instance, only the methods it
            // rejects (each impl block has its own bounds)
            // (rustc's error[..]: line, or zig's file:line:col: error: line, past its place); a
            // failure without one (the compiler didn't run) is no instance's, and stops the build
            let why = |e: &str| e.lines().find(|x| x.starts_with("error") || x.contains(": error: ")).map(|x| x.split_once(": error: ").map_or(x, |p| p.1).trim().to_string());
            let mut good: Vec<String> = Vec::new();
            for l in &wanted {
                let mut with = good.clone();
                with.push(l.clone());
                let Err(e) = build(&with, &skip) else {
                    good = with;
                    continue;
                };
                let Some(w) = why(&e) else { return Err(fail(e)) };
                let methods = methods(l, &skip);
                let mut bare = skip.clone();
                for m in &methods {
                    bare.entry(format!("{l}::{m}")).or_insert_with(|| "left out while its type was tried".into());
                }
                if methods.is_empty() || build(&with, &bare).is_err() {
                    let _ = writeln!(failed, "{l}\t{w}");
                    continue;
                }
                good = with;
                for m in &methods {
                    let key = format!("{l}::{m}");
                    if skip.contains_key(&key) {
                        continue;
                    }
                    bare.remove(&key);
                    if let Err(e) = build(&good, &bare) {
                        let Some(w) = why(&e) else { return Err(fail(e)) };
                        let entry = format!("{l}\t::{m}\t{w}");
                        if !failed.lines().any(|x| x == entry) {
                            let _ = writeln!(failed, "{entry}");
                        }
                        bare.insert(key.clone(), w.clone());
                        skip.insert(key, w);
                    }
                }
            }
            crate::build::write_if_changed(&r.out.join("instances"), &good.iter().map(|l| format!("{l}\n")).collect::<String>())?;
            crate::build::write_if_changed(&failed_file, &failed)?;
            build(&good, &skip).map_err(fail)
        }
    }
}
