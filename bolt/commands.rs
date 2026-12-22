// The commands that manage packages rather than build them: new and init, add and remove (which
// edit bolt.toml as text, so comments and layout stay), update and fetch, tree, metadata, and
// install and uninstall.
use crate::build::Build;
use crate::manifest::{self, GitRef};
use crate::resolve::{self, Lock};
use crate::toml::{self, Value};
use crate::{Opts, OrFail, fail, say, status, warn};
use std::path::{Path, PathBuf};

// ---------- new, init ----------

/// `bolt new PATH` / `bolt init [PATH]`: a package with a hello-world src/main.volt (or, with --lib,
/// a library in lib/), a .gitignore, and a git repository unless it's already in one
pub fn new_package(o: &Opts, init: bool) {
    let dir = match (o.words.first(), init) {
        (Some(p), _) => PathBuf::from(p),
        (None, true) => std::env::current_dir().or_fail(),
        (None, false) => fail("bolt new PATH: where to make the package"),
    };
    if let Some(v) = o.vcs.as_ref().filter(|v| !["git", "none"].contains(&v.as_str())) {
        fail(format!("--vcs takes git or none, not '{v}'"));
    }
    if !init && dir.exists() {
        fail(format!("{} already exists (bolt init makes a package in an existing directory)", dir.display()));
    }
    if dir.join("bolt.toml").exists() {
        fail(format!("{} already has a bolt.toml", dir.display()));
    }
    let base = crate::manifest::real_path(&dir).unwrap_or(dir.clone()).file_name().map(|n| n.to_string_lossy().to_lowercase().replace('-', "_")).unwrap_or_default();
    let name = o.name.clone().unwrap_or(base);
    if let Some(why) = manifest::bad_package_name(&name) {
        fail(format!("{why}; pick one with --name NAME"));
    }
    let mut files = vec![("bolt.toml".to_string(), format!("[package]\nname = \"{name}\"\nversion = \"0.1.0\"\n"))];
    if o.lib {
        files.push((format!("lib/{name}.volt"), "// a function other packages can call as NAME::add\npublic fn add(a: i32, b: i32) -> i32 {\n    return a + b;\n}\n".replace("NAME", &name)));
    } else {
        files.push(("src/main.volt".into(), format!("use std::io;\n\nfn main() -> void {{\n    std::println(\"hello from {name}\");\n}}\n")));
    }
    let write = |p: &Path, text: &str| std::fs::create_dir_all(p.parent().unwrap()).and_then(|_| std::fs::write(p, text)).unwrap_or_else(|e| fail(format!("can't write {}: {e}", p.display())));
    for (f, text) in files {
        let p = dir.join(&f);
        // (init, where there's code already, adds none: a second main wouldn't compile)
        let code = p.extension().is_some_and(|x| x == "volt");
        if !p.exists() && !(code && !crate::build::volt_files(p.parent().unwrap()).is_empty()) {
            write(&p, &text);
        }
    }
    let ignore = dir.join(".gitignore");
    let old = std::fs::read_to_string(&ignore).unwrap_or_default();
    if !old.lines().any(|l| l.trim() == "/target") {
        let sep = if old.is_empty() || old.ends_with('\n') { "" } else { "\n" };
        write(&ignore, &format!("{old}{sep}/target\n"));
    }
    // like cargo: a new repository, unless --vcs none or this is inside one already
    let inside = resolve::git_command().args(["rev-parse", "--is-inside-work-tree"]).current_dir(&dir).output().is_ok_and(|o| o.status.success());
    if o.vcs.as_deref() != Some("none") && !inside {
        let _ = resolve::git_command().args(["init", "-q"]).current_dir(&dir).status();
    }
    status("Created", format!("{} package `{name}`", if o.lib { "library" } else { "binary (application)" }));
}

// ---------- add, remove ----------

/// the member of the workspace here that -p names (or the only one meant)
fn member_dir(o: &Opts) -> PathBuf {
    let ws = manifest::workspace(o.manifest_path.as_deref()).or_fail();
    let i = match o.packages.as_slice() {
        [p] => ws.members.iter().position(|m| m.name == *p).unwrap_or_else(|| fail(format!("no package '{p}' in this workspace"))),
        [] if ws.default.len() == 1 => ws.default[0],
        _ => fail("pick the package to change with -p NAME"),
    };
    ws.members[i].dir.clone()
}

/// text with `name`'s entry in [section] replaced by `line` (added at the section's end, or with a
/// new section, when it isn't there), or removed when line is None
fn set_entry(text: &str, section: &str, name: &str, line: Option<&str>) -> Result<String, String> {
    let l = toml::layout(text)?;
    let eol = if text.contains("\r\n") { "\r\n" } else { "\n" };
    // the whole lines around a stretch of the text, comment and line break included
    let start = |at: usize| text[..at].rfind('\n').map_or(0, |i| i + 1);
    let end = |at: usize| text[at..].find('\n').map_or(text.len(), |i| at + i + 1);
    if l.headers.iter().any(|(h, _)| h.len() >= 2 && h[0] == section && h[1] == name) {
        return Err(format!("{name} is written as a [{section}.{name}] table: edit it in bolt.toml"));
    }
    if l.entries.iter().any(|e| e.table.is_empty() && e.key == [section]) {
        return Err(format!("{section} is written as one inline table: edit it in bolt.toml"));
    }
    // an entry's place in the section: NAME under its header, or section.NAME before any
    let key = |e: &toml::Entry| match (e.table.as_slice(), e.key.as_slice()) {
        ([t], [k, ..]) if t == section => Some(k.clone()),
        ([], [t, k, ..]) if t == section => Some(k.clone()),
        _ => None,
    };
    let all: Vec<&toml::Entry> = l.entries.iter().filter(|e| key(e).is_some()).collect();
    let found: Vec<&&toml::Entry> = all.iter().filter(|e| key(e).as_deref() == Some(name)).collect();
    // (dotted keys, geo.path = and geo.version =, are several)
    let mut out = text.to_string();
    for (i, e) in found.iter().enumerate().rev() {
        match line {
            Some(line) if i == 0 => out.replace_range(e.at.clone(), &format!("{}{line}", if e.table.is_empty() { format!("{section}.") } else { String::new() })),
            _ => out.replace_range(start(e.at.start)..end(e.at.end), ""),
        }
    }
    let Some(line) = line else {
        return if found.is_empty() { Err(format!("no dependency '{name}' in [{section}]")) } else { Ok(out) };
    };
    if !found.is_empty() {
        return Ok(out);
    }
    let header = l.headers.iter().find(|(h, _)| *h == [section]).map(|(_, at)| at.end);
    match (all.last(), header) {
        // after the section's last entry, or its header; in the middle of a file that lacks its last
        // line break, that comes first
        (Some(_), _) | (_, Some(_)) => {
            let at = end(all.last().map_or_else(|| header.unwrap(), |e| e.at.end));
            let dotted = all.last().is_some_and(|e| e.table.is_empty());
            let gap = if text[..at].ends_with('\n') { "" } else { eol };
            out.insert_str(at, &format!("{gap}{}{line}{eol}", if dotted { format!("{section}.") } else { String::new() }));
        }
        (None, None) => {
            if !out.is_empty() && !out.ends_with('\n') {
                out.push_str(eol);
            }
            if out.lines().last().is_some_and(|l| !l.trim().is_empty()) {
                out.push_str(eol);
            }
            out.push_str(&format!("[{section}]{eol}{line}{eol}"));
        }
    }
    Ok(out)
}

/// `to` as seen from the directory `from` (both canonical): ../lib/geo. None when there's no way, on
/// another Windows drive
fn relative(from: &Path, to: &Path) -> Option<PathBuf> {
    let (a, b): (Vec<_>, Vec<_>) = (from.components().collect(), to.components().collect());
    let same = a.iter().zip(&b).take_while(|(x, y)| x == y).count();
    if same == 0 {
        return None;
    }
    let up = std::iter::repeat_n(std::path::Component::ParentDir, a.len() - same);
    Some(up.chain(b[same..].iter().copied()).collect::<PathBuf>()).filter(|p| !p.as_os_str().is_empty())
}

/// a path given on the command line as the manifest in `dir` should say it: as typed when bolt runs
/// there, else from there, with / between the parts (which every system reads)
fn stored_path(typed: &str, dir: &Path) -> String {
    let here = std::env::current_dir().or_fail();
    let real = |p: &Path| crate::manifest::real_path(p).ok();
    let p = if Path::new(typed).is_absolute() || real(&here) == real(dir) {
        typed.to_string()
    } else {
        let target = real(&here.join(typed)).unwrap_or_else(|| here.join(typed));
        real(dir).and_then(|d| relative(&d, &target)).unwrap_or(target).display().to_string()
    };
    if cfg!(windows) { p.replace('\\', "/") } else { p }
}

/// --rev, --branch or --tag: which commit of --git's repository
fn git_ref(o: &Opts) -> GitRef {
    match (&o.rev, &o.branch, &o.tag) {
        (Some(r), None, None) => GitRef::Rev(r.clone()),
        (None, Some(b), None) => GitRef::Branch(b.clone()),
        (None, None, Some(t)) => GitRef::Tag(t.clone()),
        (None, None, None) => GitRef::Default,
        _ => fail("give at most one of --rev, --branch and --tag"),
    }
}

/// `bolt add [NAME[@REQ]] (--path DIR | --git URL [--rev R | --branch B | --tag T])`
pub fn add(o: &Opts) {
    let dir = member_dir(o);
    let file = dir.join("bolt.toml");
    let text = std::fs::read_to_string(&file).unwrap_or_else(|e| fail(format!("can't read {}: {e}", file.display())));
    let (given, req) = match o.words.first().map(|w| w.split_once('@').map_or((w.clone(), None), |(n, r)| (n.to_string(), Some(r.to_string())))) {
        Some((n, r)) => (Some(n), r),
        None => (None, None),
    };
    let mut parts = Vec::new();
    // what the entry names, and where that package is now (to check it)
    let (pkg_dir, shown) = if let Some(p) = &o.path {
        if o.git.is_some() || o.rev.is_some() || o.branch.is_some() || o.tag.is_some() {
            fail("a dependency is --path DIR, or --git URL with at most one of --rev, --branch and --tag");
        }
        let stored = stored_path(p, &dir);
        parts.push(format!("path = {}", toml::quote(&stored)));
        (std::env::current_dir().or_fail().join(p), format!("path {stored}"))
    } else if let Some(typed) = &o.git {
        // (a repository can be a path too)
        let url = &resolve::git_url(typed, &std::env::current_dir().or_fail());
        parts.push(format!("git = {}", toml::quote(&if url == typed { typed.clone() } else { stored_path(typed, &dir) })));
        let at = git_ref(o);
        for (k, v) in [("rev", &o.rev), ("branch", &o.branch), ("tag", &o.tag)] {
            if let Some(v) = v {
                parts.push(format!("{k} = {}", toml::quote(v)));
            }
        }
        let root = manifest::workspace(o.manifest_path.as_deref()).or_fail().root;
        let mut lock = Lock::read(&root, o.offline).or_fail();
        let (co, _) = {
            let _cache = resolve::cache_lock();
            resolve::fetch(url, &at, &mut lock).or_fail()
        };
        (co, format!("git {typed}"))
    } else {
        fail("bolt has no registry: add a dependency with --path DIR or --git URL")
    };
    if !pkg_dir.join("bolt.toml").is_file() {
        fail(format!("{} has no bolt.toml", o.path.as_ref().or(o.git.as_ref()).unwrap()));
    }
    let dep = manifest::load(&pkg_dir).or_fail();
    let name = given.unwrap_or(dep.name.clone());
    if dep.name != name {
        fail(format!("the package at {} is called '{}', not '{name}'", pkg_dir.display(), dep.name));
    }
    if dep.lib.is_none() {
        fail(format!("{name} has no library (no [lib] or lib/ directory) to depend on"));
    }
    if let Some(r) = &req {
        let rq = manifest::req(r).or_fail();
        if !rq.matches(&dep.version) {
            fail(format!("{name} is version {}, which doesn't match {r}", dep.version.text));
        }
        parts.push(format!("version = {}", toml::quote(r)));
    }
    if o.optional {
        parts.push("optional = true".into());
    }
    if o.no_default_features {
        parts.push("default-features = false".into());
    }
    if let Some(f) = o.features.iter().find(|f| !f.contains('/') && !dep.features.contains_key(*f)) {
        fail(format!("{name} has no feature '{f}'"));
    }
    if !o.features.is_empty() {
        parts.push(format!("features = [{}]", o.features.iter().map(|f| toml::quote(f)).collect::<Vec<_>>().join(", ")));
    }
    let section = if o.dev { "dev-dependencies" } else { "dependencies" };
    let line = format!("{name} = {{ {} }}", parts.join(", "));
    let new = set_entry(&text, section, &name, Some(&line)).or_fail();
    check_manifest(&dir, &new);
    std::fs::write(&file, new).unwrap_or_else(|e| fail(format!("can't write {}: {e}", file.display())));
    status("Adding", format!("{name} ({shown}) to {section}"));
}

/// fails unless text is a bolt.toml bolt can read
fn check_manifest(dir: &Path, text: &str) {
    let t = toml::parse(text).unwrap_or_else(|e| fail(format!("the edited bolt.toml wouldn't parse ({e}); left it as it was")));
    if let Err(e) = manifest::parse(dir, &t) {
        fail(format!("{e} (after the edit; left bolt.toml as it was)"));
    }
}

/// `bolt remove NAME...` (from [dev-dependencies] with --dev)
pub fn remove(o: &Opts) {
    if o.words.is_empty() {
        fail("bolt remove NAME...: which dependencies to remove");
    }
    let dir = member_dir(o);
    let file = dir.join("bolt.toml");
    let mut text = std::fs::read_to_string(&file).unwrap_or_else(|e| fail(format!("can't read {}: {e}", file.display())));
    let section = if o.dev { "dev-dependencies" } else { "dependencies" };
    for name in &o.words {
        text = set_entry(&text, section, name, None).or_fail();
    }
    check_manifest(&dir, &text);
    std::fs::write(&file, text).unwrap_or_else(|e| fail(format!("can't write {}: {e}", file.display())));
    for name in &o.words {
        status("Removing", format!("{name} from {section}"));
    }
}

// ---------- update, fetch ----------

/// resolve the workspace with `lock` (pins written back, unless --locked)
fn resolve_all(o: &Opts, lock: &mut Lock) -> resolve::Graph {
    let ws = manifest::workspace(o.manifest_path.as_deref()).or_fail();
    resolve::resolve(ws, lock).or_fail()
}

/// `bolt update [NAME...]`: git dependencies (all, or the named ones) move to their newest commit
pub fn update(o: &Opts) {
    let root = manifest::workspace(o.manifest_path.as_deref()).or_fail().root;
    let old = Lock::read(&root, o.offline).or_fail();
    let keys: Vec<(String, String)> = if o.words.is_empty() {
        let mut probe = Lock::read(&root, o.offline).or_fail();
        resolve_all(o, &mut probe).pkgs.iter().filter_map(|p| p.lock_key.clone()).collect()
    } else {
        let mut probe = Lock::read(&root, o.offline).or_fail();
        let g = resolve_all(o, &mut probe);
        o.words.iter().map(|n| g.by_name.get(n).and_then(|i| g.pkgs[*i].lock_key.clone()).unwrap_or_else(|| fail(format!("'{n}' isn't a git dependency here")))).collect()
    };
    let mut lock = Lock::read(&root, o.offline).or_fail();
    lock.unpin(&keys);
    let g = resolve_all(o, &mut lock);
    lock.write(&root, o.locked).or_fail();
    let short = |c: &str| c[..8.min(c.len())].to_string();
    let mut moved = 0;
    for p in g.pkgs.iter().filter(|p| p.lock_key.is_some()) {
        let k = p.lock_key.as_ref().unwrap();
        let (was, now) = (old.pinned(k), lock.pinned(k));
        if was != now {
            moved += 1;
            let was = was.map_or("new".to_string(), |c| short(c));
            status("Updating", format!("{} v{} ({was} -> {})", p.m.name, p.m.version.text, now.map_or(String::new(), |c| short(c))));
        }
    }
    if moved == 0 {
        status("Locking", "git dependencies are up to date");
    }
}

/// `bolt fetch`: every git dependency, into the cache (for building --offline later)
pub fn fetch(o: &Opts) {
    let root = manifest::workspace(o.manifest_path.as_deref()).or_fail().root;
    let mut lock = Lock::read(&root, o.offline).or_fail();
    let g = resolve_all(o, &mut lock);
    lock.write(&root, o.locked).or_fail();
    status("Fetched", format!("{} git dependencies", g.pkgs.iter().filter(|p| p.lock_key.is_some()).count()));
}

// ---------- tree, metadata ----------

/// how tree shows a package: name, version and where it's from
fn describe(b: &Build, p: usize) -> String {
    let pkg = &b.g.pkgs[p];
    let from = match pkg.source.strip_prefix("git+") {
        Some(g) => g.split_once('#').map_or(g.to_string(), |(u, c)| format!("{u}#{}", &c[..8.min(c.len())])),
        None => pkg.m.dir.display().to_string(),
    };
    format!("{} v{} ({from})", pkg.m.name, pkg.m.version.text)
}

/// `bolt tree`: what the selected packages use, as a tree; (*) marks a package shown above
pub fn tree(o: &Opts) {
    let b = Build::graph(o, "dev", true);
    fn node(b: &Build, p: usize, prefix: &str, seen: &mut Vec<bool>) {
        let mut kids = b.act.deps[p].clone();
        kids.sort_by(|x, y| b.g.pkgs[*x].m.name.cmp(&b.g.pkgs[*y].m.name));
        kids.dedup();
        for (i, &k) in kids.iter().enumerate() {
            let last = i + 1 == kids.len();
            let again = seen[k] && !b.act.deps[k].is_empty();
            say(&format!("{prefix}{}{}{}\n", if last { "└── " } else { "├── " }, describe(b, k), if again { " (*)" } else { "" }));
            if !again {
                seen[k] = true;
                node(b, k, &format!("{prefix}{}", if last { "    " } else { "│   " }), seen);
            }
        }
    }
    for (n, &r) in b.roots.iter().enumerate() {
        if n > 0 {
            say("\n");
        }
        say(&format!("{}\n", describe(&b, r)));
        let mut seen = vec![false; b.g.pkgs.len()];
        node(&b, r, "", &mut seen);
        let mut dev = b.act.dev_deps[r].clone();
        dev.sort();
        dev.dedup();
        if !dev.is_empty() {
            say("[dev-dependencies]\n");
            for (i, &k) in dev.iter().enumerate() {
                let last = i + 1 == dev.len();
                say(&format!("{}{}\n", if last { "└── " } else { "├── " }, describe(&b, k)));
                node(&b, k, if last { "    " } else { "│   " }, &mut seen);
            }
        }
    }
}

/// a JSON string
fn js(s: &str) -> String {
    let mut out = String::from("\"");
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\t' => out.push_str("\\t"),
            c if c.is_ascii_control() => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

fn js_list<'a>(items: impl IntoIterator<Item = &'a String>) -> String {
    format!("[{}]", items.into_iter().map(|s| js(s)).collect::<Vec<_>>().join(","))
}

/// `bolt metadata`: the workspace as JSON on one line (packages, their targets, dependencies and
/// features, and what a whole-workspace build turns on) for editors and other tools
pub fn metadata(o: &Opts) {
    let mut all = o.clone();
    all.workspace = true;
    let b = Build::graph(&all, "dev", true);
    let mut pkgs = Vec::new();
    for p in &b.g.pkgs {
        let m = &p.m;
        let deps: Vec<String> = m
            .deps
            .iter()
            .map(|d| {
                let src = match &d.source {
                    manifest::Source::Path(x) => format!("path+{}", crate::manifest::real_path(x).unwrap_or(x.clone()).display()),
                    manifest::Source::Git { url, at } => format!("git+{url}{}", if at.spec().is_empty() { String::new() } else { format!("?{}", at.spec()) }),
                };
                format!(
                    "{{\"name\":{},\"kind\":{},\"optional\":{},\"req\":{},\"source\":{},\"features\":{},\"default_features\":{}}}",
                    js(&d.name),
                    if d.dev { "\"dev\"" } else { "null" },
                    d.optional,
                    js(d.req.as_ref().map_or("*", |r| r.text.as_str())),
                    js(&src),
                    js_list(&d.features),
                    d.default_features
                )
            })
            .collect();
        let mut targets: Vec<String> = m.lib.iter().map(|l| format!("{{\"kind\":\"lib\",\"name\":{},\"src_path\":{}}}", js(&m.name), js(&l.display().to_string()))).collect();
        targets.extend(m.targets.iter().map(|t| format!("{{\"kind\":{},\"name\":{},\"src_path\":{},\"required_features\":{}}}", js(t.kind.name()), js(&t.name), js(&t.path.display().to_string()), js_list(&t.required_features))));
        let features: Vec<String> = m.features.iter().map(|(k, v)| format!("{}:{}", js(k), js_list(v))).collect();
        pkgs.push(format!(
            "{{\"name\":{},\"version\":{},\"description\":{},\"source\":{},\"manifest_path\":{},\"dependencies\":[{}],\"targets\":[{}],\"features\":{{{}}}}}",
            js(&m.name),
            js(&m.version.text),
            m.description.as_deref().map_or("null".into(), js),
            js(&p.source),
            js(&m.dir.join("bolt.toml").display().to_string()),
            deps.join(","),
            targets.join(","),
            features.join(",")
        ));
    }
    let names = |v: &[usize]| {
        let mut n: Vec<String> = v.iter().map(|p| b.g.pkgs[*p].m.name.clone()).collect();
        n.sort();
        n.dedup();
        js_list(&n)
    };
    let nodes: Vec<String> = (0..b.g.pkgs.len())
        .filter(|p| b.act.on[*p])
        .map(|p| format!("{{\"id\":{},\"dependencies\":{},\"dev_dependencies\":{},\"features\":{}}}", js(&b.g.pkgs[p].m.name), names(&b.act.deps[p]), names(&b.act.dev_deps[p]), js_list(&b.act.features[p])))
        .collect();
    let members: Vec<String> = b.g.pkgs.iter().filter(|p| p.member).map(|p| p.m.name.clone()).collect();
    say(&format!(
        "{{\"version\":1,\"workspace_root\":{},\"target_directory\":{},\"workspace_members\":{},\"packages\":[{}],\"resolve\":{{\"nodes\":[{}]}}}}\n",
        js(&b.ws_root.display().to_string()),
        js(&b.target.parent().unwrap_or(&b.target).display().to_string()),
        js_list(&members),
        pkgs.join(","),
        nodes.join(",")
    ));
}

// ---------- install, uninstall ----------

/// where install puts executables: --root, $BOLT_INSTALL_ROOT, else ~/.local (then ROOT/bin)
fn install_root(o: &Opts) -> PathBuf {
    let root = match (&o.root, std::env::var_os("BOLT_INSTALL_ROOT").filter(|r| !r.is_empty())) {
        (Some(r), _) => r.clone(),
        (None, Some(r)) => r.into(),
        (None, None) => crate::manifest::home_dir().unwrap_or_else(|| fail("HOME isn't set; pass --root DIR")).join(".local"),
    };
    std::path::absolute(&root).unwrap_or(root)
}

/// what install recorded: ROOT/share/bolt/installs.toml, package -> (source, executables)
fn installs(root: &Path) -> (PathBuf, Vec<(String, String, Vec<String>)>) {
    let file = root.join("share/bolt/installs.toml");
    let mut v = Vec::new();
    if let Ok(src) = std::fs::read_to_string(&file) {
        let t = toml::parse(&src).unwrap_or_else(|e| fail(format!("{}: {e}", file.display())));
        for e in t.get("install").and_then(Value::as_array).unwrap_or(&[]) {
            let e = e.as_table().unwrap_or_else(|| fail(format!("{} is damaged", file.display())));
            let s = |k: &str| e.get(k).and_then(Value::as_str).unwrap_or("").to_string();
            let bins = e.get("bins").and_then(Value::as_array).unwrap_or(&[]).iter().filter_map(|b| b.as_str().map(String::from)).collect();
            v.push((s("package"), s("source"), bins));
        }
    }
    (file, v)
}

fn write_installs(file: &Path, v: &[(String, String, Vec<String>)]) {
    let mut out = String::from("# written by bolt install: which package each executable came from\n");
    for (p, s, bins) in v {
        out.push_str(&format!("\n[[install]]\npackage = {}\nsource = {}\nbins = [{}]\n", toml::quote(p), toml::quote(s), bins.iter().map(|b| toml::quote(b)).collect::<Vec<_>>().join(", ")));
    }
    std::fs::create_dir_all(file.parent().unwrap()).and_then(|_| std::fs::write(file, out)).unwrap_or_else(|e| fail(format!("can't write {}: {e}", file.display())));
}

/// `bolt install [--path DIR | --git URL] [--root DIR]`: build a package's executables with the
/// release profile and copy them to ROOT/bin
pub fn install(o: &Opts) {
    let root = install_root(o);
    let mut b_opts = o.clone();
    if let Some(url) = &o.git {
        if o.path.is_some() {
            fail("install takes --path DIR or --git URL, not both");
        }
        let url = &resolve::git_url(url, &std::env::current_dir().or_fail());
        let at = git_ref(o);
        let mut lock = Lock::default();
        lock.offline = o.offline;
        let (co, _) = {
            let _cache = resolve::cache_lock();
            resolve::fetch(url, &at, &mut lock).or_fail()
        };
        // a checkout is shared: build it in the cache's own target directory
        b_opts.target_dir = Some(o.target_dir.clone().unwrap_or_else(|| resolve::cache_dir().join("install-target").join(format!("{:016x}", resolve::fnv64(url)))));
        b_opts.manifest_path = Some(co);
    } else {
        b_opts.manifest_path = Some(PathBuf::from(o.path.as_deref().unwrap_or(".")));
    }
    let start = std::time::Instant::now();
    let mut b = Build::new(&b_opts, "release", false);
    let [p] = b.roots[..] else { fail("that's a workspace: install one member with --path MEMBER_DIR") };
    let mut exes = b.install_exes(p).or_fail();
    if let Some(n) = o.bins.iter().find(|n| !exes.iter().any(|e| e.name == **n)) {
        fail(format!("package {} has no bin called '{n}'", b.g.pkgs[p].m.name));
    }
    if !o.bins.is_empty() {
        exes.retain(|e| o.bins.contains(&e.name));
    }
    let m_name = b.g.pkgs[p].m.name.clone();
    if exes.is_empty() {
        fail(format!("package {m_name} has no executables to install"));
    }
    let (file, mut records) = installs(&root);
    let bin_dir = root.join("bin");
    for e in &exes {
        let dest = bin_dir.join(format!("{}{}", e.name, std::env::consts::EXE_SUFFIX));
        if dest.exists() && !o.force {
            let owner = records.iter().find(|r| r.2.contains(&e.name)).map(|r| r.0.clone());
            fail(match owner {
                Some(pk) if pk == m_name => format!("package {m_name} is already installed in {} (pass --force to reinstall it)", root.display()),
                _ => format!("{} already exists (pass --force to overwrite it)", dest.display()),
            });
        }
    }
    b.executables(&exes).or_fail();
    b.finished(start);
    std::fs::create_dir_all(&bin_dir).unwrap_or_else(|e| fail(format!("can't make {}: {e}", bin_dir.display())));
    for e in &exes {
        let dest = bin_dir.join(format!("{}{}", e.name, std::env::consts::EXE_SUFFIX));
        // copy next to it, then rename: a running copy of the old one keeps working
        let tmp = bin_dir.join(format!(".{}.{}.bolt-tmp", e.name, std::process::id()));
        std::fs::copy(&e.out, &tmp).unwrap_or_else(|err| fail(format!("can't copy {} to {}: {err}", e.out.display(), tmp.display())));
        std::fs::rename(&tmp, &dest).unwrap_or_else(|err| {
            let _ = std::fs::remove_file(&tmp);
            fail(format!("can't replace {}: {err}{}", dest.display(), if cfg!(windows) { " (is it running?)" } else { "" }))
        });
        status("Installing", dest.display());
    }
    let names: Vec<String> = exes.iter().map(|e| e.name.clone()).collect();
    for r in records.iter_mut() {
        r.2.retain(|b| !names.contains(b));
    }
    records.retain(|r| r.0 != m_name && !r.2.is_empty());
    records.push((m_name.clone(), b.g.pkgs[p].source.clone(), names.clone()));
    write_installs(&file, &records);
    let list = names.iter().map(|n| format!("`{n}`")).collect::<Vec<_>>().join(", ");
    status("Installed", format!("package `{m_name} v{}` (executable{} {list})", b.g.pkgs[p].m.version.text, if names.len() > 1 { "s" } else { "" }));
    let on_path = std::env::split_paths(&std::env::var_os("PATH").unwrap_or_default()).any(|d| d == bin_dir);
    if !on_path {
        warn(format!("add {} to your PATH to run the installed executables", bin_dir.display()));
    }
}

/// `bolt uninstall NAME...`: remove what install put in ROOT/bin for these packages
pub fn uninstall(o: &Opts) {
    if o.words.is_empty() {
        fail("bolt uninstall NAME...: which packages to remove");
    }
    let root = install_root(o);
    let (file, mut records) = installs(&root);
    for name in &o.words {
        let i = records.iter().position(|r| r.0 == *name).unwrap_or_else(|| fail(format!("package '{name}' isn't installed in {}", root.display())));
        for b in &records[i].2 {
            let p = root.join("bin").join(format!("{b}{}", std::env::consts::EXE_SUFFIX));
            match std::fs::remove_file(&p) {
                Err(e) if e.kind() != std::io::ErrorKind::NotFound => fail(format!("can't remove {}: {e}", p.display())),
                _ => status("Removing", p.display()),
            }
        }
        records.remove(i);
    }
    write_installs(&file, &records);
}

