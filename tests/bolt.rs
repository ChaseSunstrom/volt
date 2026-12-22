// bolt end to end: a new package with a path dependency, a git dependency (a local repo), a build
// file with steps, tests, and libraries that aren't rebuilt when nothing changed; workspaces,
// features, profiles and targets; every command (add/remove, update, tree, metadata, install...); and
// mistakes, stale caches and awkward directories.
mod common;
use std::path::{Path, PathBuf};
use std::process::{Command, Output, Stdio};

/// write a file, making its directories
fn write(p: &Path, text: &str) {
    std::fs::create_dir_all(p.parent().unwrap()).unwrap();
    std::fs::write(p, text).unwrap();
}

/// stdout and stderr of a command that must have succeeded
fn ok(o: Output, what: &str) -> String {
    let (out, err) = (String::from_utf8_lossy(&o.stdout).to_string(), String::from_utf8_lossy(&o.stderr).to_string());
    assert!(o.status.success(), "{what} failed\n--- stdout\n{out}\n--- stderr\n{err}");
    out + "\n" + &err
}

/// a directory as a file:// URL's path: forward slashes, and a drive letter after a slash (file:///C:/x)
fn file_url_path(p: &std::path::Path) -> String {
    let s = p.display().to_string().replace('\\', "/");
    if s.starts_with('/') { s } else { format!("/{s}") }
}

#[test]
fn bolt() {
    let tmp = Path::new(env!("CARGO_TARGET_TMPDIR")).join(format!("bolt-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&tmp);
    std::fs::create_dir_all(&tmp).unwrap();
    let bolt = |dir: &Path, args: &[&str]| {
        Command::new(env!("CARGO_BIN_EXE_bolt"))
            .args(args)
            .current_dir(dir)
            .env("VOLTC", common::voltc())
            .env("BOLT_HOME", tmp.join("cache"))
            .output()
            .unwrap()
    };
    let git = |dir: &Path, args: &[&str]| {
        let o = Command::new("git").args(["-c", "user.name=t", "-c", "user.email=t@t", "-c", "init.defaultBranch=main"]).args(args).current_dir(dir).output().unwrap();
        ok(o, &format!("git {}", args.join(" ")));
    };

    // a path dependency
    write(&tmp.join("mathx/bolt.toml"), "[package]\nname = \"mathx\"\nversion = \"0.1.0\"\n");
    // a package's operator is a package fn like any other (its C name spells the symbol as a word)
    let meters = "public struct meters {\n    public n: i32;\n}\npublic attach operator +(this: meters, o: meters) -> meters {\n    return { n: this.n + o.n };\n}\n";
    write(&tmp.join("mathx/lib/ops.volt"), &format!("public fn triple(x: i32) -> i32 {{ return x * 3; }}\n{meters}"));
    // a git dependency, which itself depends on mathx by path
    let greet = tmp.join("greet");
    write(&greet.join("bolt.toml"), &format!("[package]\nname = \"greet\"\nversion = \"1.0.0\"\n\n[dependencies]\nmathx = {{ path = '{}' }}\n", tmp.join("mathx").display()));
    write(&greet.join("lib/greet.volt"), "use std::io;\npublic fn hello(who: str) -> void { std::println(\"hello {} x{}\", who, mathx::triple(2)); }\n");
    git(&greet, &["init", "-q"]);
    git(&greet, &["add", "."]);
    git(&greet, &["commit", "-q", "-m", "v1"]);

    ok(bolt(&tmp, &["new", "app"]), "bolt new");
    let app = tmp.join("app");
    write(
        &app.join("bolt.toml"),
        &format!(
            "[package]\nname = \"app\"\nversion = \"0.1.0\"\n\n[dependencies]\nmathx = {{ path = \"../mathx\" }}\ngreet = {{ git = \"file://{}\" }}\n\n[build]\nfiles = [\"build.volt\"]\n",
            file_url_path(&greet)
        ),
    );
    write(
        &app.join("src/main.volt"),
        "use std::io;\nfn main() -> void {\n    greet::hello(\"app\");\n    val m: mathx::meters = { n: 2 };\n    std::println(\"{} {} {}\", mathx::triple(5), std::process::arg(1) ?? \"-\", (m + m).n);\n}\n",
    );
    write(
        &app.join("build.volt"),
        "fn main() -> void {\n    val word = bolt::option(\"word\", \"plain\");\n    bolt::c_source(\"native/add.c\");\n    bolt::link_c(\"m\");\n    bolt::cc_arg(\"-DADD_BIAS=0\");\n    bolt::exe(\"tool\", \"tools\");\n    bolt::step(\"demo\");\n    bolt::cmd(\"demo\", \"echo\", \"step says\", word);\n    bolt::cmd(\"demo\", \"sh\", \"-c\", \"IFS=; echo cc: $BOLT_CC_ARGS\");\n    bolt::run(\"demo\", \"app\", \"from-step\");\n    bolt::run(\"demo\", \"tool\");\n}\n",
    );
    // ADD_BIAS comes from the build file's cc_arg
    write(&app.join("native/add.c"), "int c_add(int a, int b) { return a + b + ADD_BIAS; }\n");
    write(&app.join("tools/tool.volt"), "use std::io;\nextern \"C\" fn c_add(a: i32, b: i32) -> i32;\nfn main() -> void { std::println(\"tool {}\", c_add(40, 2)); }\n");
    write(&app.join("tests/sums.volt"), "fn main() -> i32 { return mathx::triple(0); }\n");

    let out = ok(bolt(&app, &["run", "--", "arg1"]), "bolt run");
    assert!(out.contains("hello app x6\n15 arg1 4"), "{out}");
    let lock = std::fs::read_to_string(app.join("bolt.lock")).unwrap();
    assert!(lock.contains("commit = \""), "{lock}");

    // nothing changed: libraries aren't compiled again
    let out = ok(bolt(&app, &["build"]), "bolt build");
    assert!(!out.contains("Compiling mathx") && !out.contains("Compiling std"), "{out}");

    let out = ok(bolt(&app, &["build", "demo", "-Dword=loud"]), "bolt build demo");
    assert!(out.contains("step says loud") && out.contains("15 from-step") && out.contains("tool 42"), "{out}");
    // steps see what the executables were linked with, one per line
    assert!(out.contains("native/add.c\n-lm\n-DADD_BIAS=0\n"), "{out}");

    let out = ok(bolt(&app, &["run", "--release", "--bin", "app"]), "bolt run --release");
    assert!(out.contains("hello app x6") && app.join("target/release/deps/libstd.a").is_file(), "{out}");

    let out = ok(bolt(&app, &["test"]), "bolt test");
    assert!(out.contains("test sums ... ok"), "{out}");

    // test blocks in the package's own sources run beside tests/ (a line each, picked by name); a
    // dependency's don't
    let main_src = std::fs::read_to_string(app.join("src/main.volt")).unwrap();
    write(&app.join("src/main.volt"), &format!("{main_src}test \"triples\" {{\n    try std::testing::assert_eq(mathx::triple(2), 6);\n}}\ntest \"other\" {{\n}}\n"));
    write(&tmp.join("mathx/lib/ops.volt"), &format!("public fn triple(x: i32) -> i32 {{ return x * 3; }}\n{meters}test \"never runs\" {{\n    try std::testing::assert(false);\n}}\n"));
    // the package's library has its own (run from source, so they reach its unexported code)
    write(&app.join("lib/extra.volt"), "fn seven() -> i32 { return 7; }\ntest \"seven\" {\n    try std::testing::assert_eq(seven(), 7);\n}\n");
    let out = ok(bolt(&app, &["test"]), "bolt test (test blocks)");
    assert!(out.contains("test sums ... ok") && out.contains("test triples ... ok") && out.contains("test other ... ok") && out.contains("test seven ... ok") && !out.contains("never runs") && out.contains("4 passed; 0 failed"), "{out}");
    let out = ok(bolt(&app, &["test", "trip"]), "bolt test trip");
    assert!(out.contains("test triples ... ok") && !out.contains("test other") && !out.contains("test sums") && out.contains("1 passed; 0 failed"), "{out}");

    // the lock keeps the commit even after the dependency moves on
    write(&greet.join("lib/greet.volt"), "use std::io;\npublic fn hello(who: str) -> void { std::println(\"changed\"); }\n");
    git(&greet, &["commit", "-q", "-am", "v2"]);
    let out = ok(bolt(&app, &["run"]), "bolt run (locked)");
    assert!(out.contains("hello app x6"), "{out}");

    // a package can bring its own std
    let alt = tmp.join("alt");
    let alt_std = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/std_alt");
    write(&alt.join("bolt.toml"), &format!("[package]\nname = \"alt\"\nversion = \"0.1.0\"\n\n[std]\npath = '{}'\n", alt_std.display()));
    write(&alt.join("src/main.volt"), "use std::out;\nfn main() -> void { std::say(\"custom std {}\", 1); }\n");
    let out = ok(bolt(&alt, &["run"]), "bolt run (custom std)");
    assert!(out.contains("custom std 1"), "{out}");

    // switching std rebuilds the cached libstd.a
    let sw = tmp.join("sw");
    write(&sw.join("bolt.toml"), "[package]\nname = \"sw\"\nversion = \"0.1.0\"\n");
    write(&sw.join("src/main.volt"), "use std::io;\nfn main() -> void { std::println(\"default std\"); }\n");
    assert!(ok(bolt(&sw, &["run"]), "bolt run (default std)").contains("default std"));
    write(&sw.join("bolt.toml"), &format!("[package]\nname = \"sw\"\nversion = \"0.1.0\"\n\n[std]\npath = '{}'\n", alt_std.display()));
    write(&sw.join("src/main.volt"), "use std::out;\nfn main() -> void { std::say(\"switched\"); }\n");
    assert!(ok(bolt(&sw, &["run"]), "bolt run (switched std)").contains("switched"));

    // steps that depend on each other, and arguments that would break the directive lines
    write(&sw.join("bolt.toml"), "[package]\nname = \"sw\"\nversion = \"0.1.0\"\n\n[build]\nfiles = [\"build.volt\"]\n");
    write(&sw.join("src/main.volt"), "fn main() -> void {}\n");
    write(&sw.join("build.volt"), "fn main() -> void {\n    bolt::step(\"a\");\n    bolt::step(\"b\");\n    bolt::depends(\"a\", \"b\");\n    bolt::depends(\"b\", \"a\");\n    bolt::step(\"t\");\n    bolt::cmd(\"t\", \"echo\", bolt::option(\"arg\", \"x\"));\n}\n");
    let o = bolt(&sw, &["build", "a"]);
    assert!(!o.status.success() && String::from_utf8_lossy(&o.stderr).contains("steps depend on each other: a -> b -> a"), "{}", String::from_utf8_lossy(&o.stderr));
    let o = bolt(&sw, &["build", "t", "-Darg=tab\there"]);
    assert!(!o.status.success() && String::from_utf8_lossy(&o.stderr).contains("can't contain tabs"), "{}", String::from_utf8_lossy(&o.stderr));

    // build files compile against the build's std, whatever $VOLT_STD says; and a $VOLT_STD that
    // isn't a directory is named as the problem
    let pinned = tmp.join("pinned");
    let real_std = Path::new(env!("CARGO_MANIFEST_DIR")).join("std");
    write(&pinned.join("bolt.toml"), &format!("[package]\nname = \"pinned\"\nversion = \"0.1.0\"\n\n[std]\npath = '{}'\n\n[build]\nfiles = [\"build.volt\"]\n", real_std.display()));
    write(&pinned.join("src/main.volt"), "fn main() -> void {}\n");
    write(&pinned.join("build.volt"), "fn main() -> void {}\n");
    let stale = tmp.join("no-such-std");
    let o = Command::new(env!("CARGO_BIN_EXE_bolt")).arg("build").current_dir(&pinned).env("VOLTC", common::voltc()).env("BOLT_HOME", tmp.join("cache")).env("VOLT_STD", &stale).output().unwrap();
    ok(o, "bolt build ([std] path, a stale $VOLT_STD)");
    let o = Command::new(common::voltc()).arg("std-dir").env("VOLT_STD", &stale).output().unwrap();
    let err = String::from_utf8_lossy(&o.stderr);
    assert!(!o.status.success() && err.contains("$VOLT_STD") && err.contains("no-such-std"), "{err}");

    // a dependency's build file adds C flags (-I, -D) that its own library and the programs built on
    // it get, like Cargo's build-script link lines
    let cdep = tmp.join("cdep");
    write(&cdep.join("include/cdep.h"), "static inline int cdep_scale(int x) { return x * CDEP_SCALE; }\n");
    write(&cdep.join("bolt.toml"), "[package]\nname = \"cdep\"\nversion = \"0.1.0\"\n\n[build]\nfiles = [\"build.volt\"]\n");
    write(&cdep.join("build.volt"), &format!("fn main() -> void {{\n    bolt::cc_arg(\"-I{}\");\n    bolt::cc_arg(\"-DCDEP_SCALE=7\");\n}}\n", cdep.join("include").display().to_string().replace('\\', "/")));
    write(&cdep.join("lib/cdep.volt"), "use {{ \"cdep.h\" }} as c;\npublic fn scaled(x: i32) -> i32 {{ return c::cdep_scale(x); }}\n".replace("{{", "{").replace("}}", "}").as_str());
    let uses_cdep = tmp.join("uses_cdep");
    write(&uses_cdep.join("bolt.toml"), &format!("[package]\nname = \"uses_cdep\"\nversion = \"0.1.0\"\n\n[dependencies]\ncdep = {{ path = '{}' }}\n", cdep.display()));
    write(&uses_cdep.join("src/main.volt"), "use std::io;\nfn main() -> void { std::println(\"scaled {}\", cdep::scaled(6)); }\n");
    let out = ok(bolt(&uses_cdep, &["run"]), "bolt run (a dependency's build-file flags)");
    assert!(out.contains("scaled 42"), "{out}");

    // a dependency can't smuggle git options in through its url
    let evil = tmp.join("evil");
    write(&evil.join("bolt.toml"), "[package]\nname = \"evil\"\nversion = \"0.1.0\"\n\n[dependencies]\nx = { git = \"--upload-pack=touch /tmp/pwned\" }\n");
    write(&evil.join("src/main.volt"), "fn main() -> void {}\n");
    let o = bolt(&evil, &["build"]);
    assert!(!o.status.success() && String::from_utf8_lossy(&o.stderr).contains("can't start with '-'"));

    let bad = bolt(&app, &["build", "nope"]);
    assert!(!bad.status.success() && String::from_utf8_lossy(&bad.stderr).contains("no step 'nope'"));

    // --error-limit goes through to voltc: two errors, one shown
    let two = tmp.join("two");
    write(&two.join("bolt.toml"), "[package]\nname = \"two\"\nversion = \"0.1.0\"\n");
    write(&two.join("src/main.volt"), "fn a() -> i32 { return true; }\nfn b() -> i32 { return \"b\"; }\nfn main() -> void {}\n");
    let o = bolt(&two, &["check", "--error-limit", "1"]);
    let err = String::from_utf8_lossy(&o.stderr);
    assert!(!o.status.success() && err.contains("aborting due to 2 errors (1 shown") && !err.contains("found str"), "{err}");
    let _ = std::fs::remove_dir_all(&tmp);
}

/// a scratch directory for one test, and bolt run with its cache inside it
struct Env {
    tmp: PathBuf,
}

impl Env {
    fn new(name: &str) -> Env {
        let tmp = Path::new(env!("CARGO_TARGET_TMPDIR")).join(format!("bolt-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&tmp);
        std::fs::create_dir_all(&tmp).unwrap();
        Env { tmp }
    }
    fn command(&self, dir: &Path, args: &[&str]) -> Command {
        let mut c = Command::new(env!("CARGO_BIN_EXE_bolt"));
        c.args(args).current_dir(dir).env("VOLTC", common::voltc()).env("BOLT_HOME", self.tmp.join("cache")).env_remove("BOLT_INSTALL_ROOT");
        c
    }
    fn run(&self, dir: &Path, args: &[&str]) -> Output {
        self.command(dir, args).output().unwrap()
    }
    /// stdout + stderr of a bolt command that must succeed
    fn ok(&self, dir: &Path, args: &[&str]) -> String {
        ok(self.run(dir, args), &format!("bolt {}", args.join(" ")))
    }
    /// stderr of a bolt command that must fail
    fn fails(&self, dir: &Path, args: &[&str]) -> String {
        let o = self.run(dir, args);
        let err = String::from_utf8_lossy(&o.stderr).to_string();
        assert!(!o.status.success(), "bolt {} should fail\n{}{err}", args.join(" "), String::from_utf8_lossy(&o.stdout));
        err
    }
    fn git(&self, dir: &Path, args: &[&str]) {
        let o = Command::new("git").args(["-c", "user.name=t", "-c", "user.email=t@t", "-c", "init.defaultBranch=main"]).args(args).current_dir(dir).output().unwrap();
        ok(o, &format!("git {}", args.join(" ")));
    }
}

impl Drop for Env {
    fn drop(&mut self) {
        if !std::thread::panicking() {
            let _ = std::fs::remove_dir_all(&self.tmp);
        }
    }
}

#[test]
fn workspace_features_profiles() {
    let e = Env::new("ws");
    let ws = e.tmp.join("ws");
    // a virtual workspace: members by glob, one target/ and bolt.lock, profiles for everyone
    write(&ws.join("bolt.toml"), "[workspace]\nmembers = [\"crates/*\"]\n\n[profile.fast]\ninherits = \"release\"\ncc-flags = [\"-DFAST=1\"]\n");
    let c = ws.join("crates");
    write(&c.join("helper/bolt.toml"), "[package]\nname = \"helper\"\nversion = \"0.3.1\"\n");
    write(&c.join("helper/lib/helper.volt"), "public fn name() -> str { return \"helper\"; }\n");
    write(
        &c.join("core/bolt.toml"),
        "[package]\nname = \"core\"\nversion = \"0.1.0\"\n\n[dependencies]\nhelper = { path = \"../helper\", version = \"0.3\", optional = true }\n\n[features]\ndefault = [\"loud\"]\nloud = []\nextra = [\"dep:helper\"]\n",
    );
    write(
        &c.join("core/lib/core.volt"),
        "public fn describe() -> str {\n    comptime if (@cfg(\"feature\", \"loud\")) {\n        return \"LOUD\";\n    }\n    return \"quiet\";\n}\npublic fn extra() -> str {\n    comptime if (@cfg(\"feature\", \"extra\")) {\n        return helper::name();\n    }\n    return \"-\";\n}\n",
    );
    write(&c.join("app/bolt.toml"), "[package]\nname = \"app\"\nversion = \"0.1.0\"\n\n[dependencies]\ncore = { path = \"../core\", features = [\"extra\"] }\n\n[features]\nfancy-ui = []\n\n[build]\nfiles = [\"build.volt\"]\n");
    write(&c.join("app/src/main.volt"), "use std::io;\nfn main() -> void { std::println(\"app {} {}\", core::describe(), core::extra()); }\n");
    // a build file sees the profile and the package's features
    write(&c.join("app/build.volt"), "use std::io;\nfn main() -> void { std::println(\"build file: {} {}\", bolt::profile(), bolt::feature(\"fancy-ui\")); }\n");
    write(
        &c.join("quiet/bolt.toml"),
        "[package]\nname = \"quiet\"\nversion = \"0.1.0\"\n\n[dependencies]\ncore = { path = \"../core\", default-features = false }\n\n[features]\nshout = [\"core/loud\"]\n",
    );
    write(
        &c.join("quiet/src/main.volt"),
        "use std::io;\nfn main() -> void {\n    comptime if (@cfg(\"feature\", \"shout\")) {\n        std::print(\"shouting \");\n    }\n    std::println(\"quiet {} {}\", core::describe(), core::extra());\n}\n",
    );

    // the root builds every member into one target/
    let out = e.ok(&ws, &["build"]);
    assert!(out.contains("Compiling core v0.1.0") && out.contains("Finished `dev` profile"), "{out}");
    assert!(ws.join(format!("target/debug/app{}", std::env::consts::EXE_SUFFIX)).is_file() && ws.join(format!("target/debug/quiet{}", std::env::consts::EXE_SUFFIX)).is_file() && !c.join("app/target").exists());

    // each package's features: defaults, a dependency's features, --no-default-features off the dependency
    assert!(e.ok(&ws, &["run", "-p", "app"]).contains("app LOUD helper"));
    assert!(e.ok(&ws, &["build", "-p", "app", "--release", "--features", "fancy-ui"]).contains("build file: release true"));
    assert!(e.ok(&c.join("quiet"), &["run"]).contains("quiet quiet -"));
    assert!(e.ok(&ws, &["run", "-p", "quiet", "--features", "shout"]).contains("shouting quiet LOUD -"));
    assert!(e.ok(&ws, &["run", "-p", "quiet", "--features", "core/extra"]).contains("quiet quiet helper"));
    assert!(e.ok(&ws, &["run", "-p", "quiet", "--all-features"]).contains("shouting quiet LOUD -"));
    let err = e.fails(&ws, &["build", "-p", "app", "--features", "nope"]);
    assert!(err.contains("package app has no feature 'nope'"), "{err}");
    let err = e.fails(&ws, &["run"]);
    assert!(err.contains("several executables"), "{err}");

    // profiles: release and a custom one, each in its own directory
    let out = e.ok(&ws, &["build", "-p", "app", "--profile", "fast", "-v"]);
    assert!(ws.join(format!("target/fast/app{}", std::env::consts::EXE_SUFFIX)).is_file() && out.contains("-DFAST=1") && out.contains("--release"), "{out}");
    assert!(e.ok(&ws, &["build", "-p", "app", "--release"]).contains("Finished `release` profile [optimized]"));
    let err = e.fails(&ws, &["build", "--profile", "nope"]);
    assert!(err.contains("no profile 'nope'"), "{err}");

    // version requirements are checked against the dependency's [package] version
    write(&c.join("core/bolt.toml"), &std::fs::read_to_string(c.join("core/bolt.toml")).unwrap().replace("\"0.3\"", "\"^0.4\""));
    let err = e.fails(&ws, &["build"]);
    assert!(err.contains("core needs helper ^0.4, but") && err.contains("is 0.3.1"), "{err}");
    write(&c.join("core/bolt.toml"), &std::fs::read_to_string(c.join("core/bolt.toml")).unwrap().replace("\"^0.4\"", "\">=0.3.1, <0.4\""));

    // default-members that name nothing are an error, not an empty build
    let root_toml = std::fs::read_to_string(ws.join("bolt.toml")).unwrap();
    write(&ws.join("bolt.toml"), &root_toml.replace("members = [\"crates/*\"]", "members = [\"crates/*\"]\ndefault-members = [\"crates/gone\"]"));
    let err = e.fails(&ws, &["build"]);
    assert!(err.contains("default-members") && err.contains("crates/gone"), "{err}");
    write(&ws.join("bolt.toml"), &root_toml);

    // tree and metadata
    let tree = e.ok(&ws, &["tree", "-p", "app"]);
    assert!(tree.contains("app v0.1.0") && tree.contains("└── core v0.1.0") && tree.contains("    └── helper v0.3.1"), "{tree}");
    let meta = e.ok(&ws, &["metadata"]);
    for want in ["\"workspace_members\":[", "\"name\":\"quiet\"", "\"features\":{\"default\":[\"loud\"]", "\"kind\":\"bin\"", "\"target_directory\":"] {
        assert!(meta.contains(want), "metadata lacks {want}\n{meta}");
    }

    // check: types only, no libraries built
    write(&c.join("helper/lib/helper.volt"), "public fn name() -> str { return 1; }\n");
    let err = e.fails(&ws, &["check", "-p", "helper"]);
    assert!(err.contains("helper.volt") && err.contains("error"), "{err}");
    write(&c.join("helper/lib/helper.volt"), "public fn name() -> str { return \"helper\"; }\n");
    assert!(e.ok(&ws, &["check", "--workspace"]).contains("Finished"));
}

#[test]
fn targets_and_commands() {
    let e = Env::new("cmds");
    let t = &e.tmp;
    assert!(e.ok(t, &["--version"]).starts_with("bolt "));
    e.ok(t, &["new", "tools", "--lib"]);
    assert!(t.join("tools/lib/tools.volt").is_file() && !t.join("tools/src").exists());
    write(&t.join("tools/lib/tools.volt"), "public fn twice(x: i32) -> i32 { return x * 2; }\n");
    // a library's test blocks test its unexported code too
    write(&t.join("tools/lib/inner.volt"), "fn halve(x: i32) -> i32 { return x / 2; }\ntest \"halves\" {\n    try std::testing::assert_eq(halve(twice(5)), 5);\n}\n");
    let out = e.ok(&t.join("tools"), &["test"]);
    assert!(out.contains("test halves ... ok") && out.contains("1 passed; 0 failed"), "{out}");
    write(&t.join("testutil/bolt.toml"), "[package]\nname = \"testutil\"\n\n[features]\nstrict = []\n");
    write(&t.join("testutil/lib/t.volt"), "public fn expect(ok: bool) -> i32 { if (ok) { return 0; } return 1; }\n");

    std::fs::create_dir_all(t.join("app")).unwrap();
    e.ok(&t.join("app"), &["init"]);
    let app = t.join("app");
    assert!(app.join("bolt.toml").is_file() && app.join("src/main.volt").is_file());

    // add and remove keep the rest of the file as written
    let manifest = std::fs::read_to_string(app.join("bolt.toml")).unwrap() + "# keep this comment\n";
    write(&app.join("bolt.toml"), &manifest);
    let out = e.ok(&app, &["add", "--path", "../tools"]);
    assert!(out.contains("Adding tools"), "{out}");
    e.ok(&app, &["add", "testutil", "--path", "../testutil", "--dev"]);
    e.ok(&app, &["add", "--path", "../testutil"]);
    e.ok(&app, &["remove", "testutil"]);
    let m = std::fs::read_to_string(app.join("bolt.toml")).unwrap();
    assert!(m.contains("[dependencies]\ntools = { path = \"../tools\" }") && m.contains("[dev-dependencies]\ntestutil = { path = \"../testutil\" }") && m.contains("# keep this comment"), "{m}");
    assert!(!m.split("[dev-dependencies]").next().unwrap().contains("testutil"), "{m}");
    assert!(e.fails(&app, &["remove", "nothing"]).contains("no dependency 'nothing'"));
    assert!(e.fails(&app, &["add", "--path", "../nowhere"]).contains("nowhere"));
    assert_eq!(std::fs::read_to_string(app.join("bolt.toml")).unwrap(), m, "a failed add leaves bolt.toml alone");

    // every kind of target
    write(&app.join("src/main.volt"), "use std::io;\nfn main() -> void { std::println(\"main {}\", tools::twice(2)); }\n");
    write(&app.join("examples/demo.volt"), "use std::io;\nfn main() -> void { std::println(\"demo {}\", std::process::arg(1) ?? \"-\"); }\n");
    write(&app.join("tests/unit.volt"), "fn main() -> i32 { return testutil::expect(tools::twice(3) == 6); }\n");
    write(&app.join("tests/multi/main.volt"), "fn main() -> i32 { return testutil::expect(helper() == 7); }\n");
    write(&app.join("tests/multi/helper.volt"), "fn helper() -> i32 { return 7; }\n");
    write(&app.join("benches/speed.volt"), "fn main() -> void { var s: u64 = 0; for (i) in 0..1000 { s += @cast<u64>(i); } }\n");

    assert!(e.ok(&app, &["run"]).contains("main 4"));
    assert!(e.ok(&app, &["run", "--example", "demo", "--", "hi"]).contains("demo hi"));
    let out = e.ok(&app, &["test"]);
    assert!(out.contains("test multi ... ok") && out.contains("test unit ... ok") && out.contains("test result: ok. 2 passed; 0 failed"), "{out}");
    let out = e.ok(&app, &["test", "mul"]);
    assert!(out.contains("test multi ... ok") && !out.contains("test unit"), "{out}");
    e.ok(&app, &["test", "--no-run"]);
    // a dev-dependency's features, for the builds that use it
    e.ok(&app, &["test", "--no-run", "--features", "testutil/strict"]);
    assert!(app.join(format!("target/debug/tests/unit{}", std::env::consts::EXE_SUFFIX)).is_file());
    let out = e.ok(&app, &["bench"]);
    assert!(out.contains("bench speed ... ") && app.join(format!("target/release/benches/speed{}", std::env::consts::EXE_SUFFIX)).is_file(), "{out}");
    write(&app.join("tests/broken.volt"), "fn main() -> i32 { return 3; }\n");
    let o = e.run(&app, &["test"]);
    let out = String::from_utf8_lossy(&o.stdout).to_string();
    assert!(!o.status.success() && out.contains("test broken ... FAILED") && out.contains("1 failed"), "{out}");
    std::fs::remove_file(app.join("tests/broken.volt")).unwrap();
    // dev-dependencies are only for tests, examples and benches
    write(&app.join("src/main.volt"), "fn main() -> i32 { return testutil::expect(true); }\n");
    assert!(e.fails(&app, &["build"]).contains("testutil"));
    write(&app.join("src/main.volt"), "use std::io;\nfn main() -> void { std::println(\"main {}\", tools::twice(2)); }\n");

    // quiet and verbose, parallel
    let o = e.run(&app, &["build", "-q", "-j", "2"]);
    assert!(o.status.success() && o.stderr.is_empty(), "{}", String::from_utf8_lossy(&o.stderr));
    assert!(e.ok(&app, &["build", "-v", "--all-targets"]).contains("Running `"));

    // install and uninstall
    let root = t.join("root");
    let out = e.ok(t, &["install", "--path", "app", "--root", root.to_str().unwrap()]);
    assert!(out.contains("Installed package `app v0.1.0`"), "{out}");
    let o = Command::new(root.join("bin/app")).output().unwrap();
    assert_eq!(String::from_utf8_lossy(&o.stdout), "main 4\n");
    assert!(e.fails(t, &["install", "--path", "app", "--root", root.to_str().unwrap()]).contains("--force"));
    e.ok(t, &["install", "--path", "app", "--root", root.to_str().unwrap(), "--force"]);
    e.ok(t, &["uninstall", "app", "--root", root.to_str().unwrap()]);
    assert!(!root.join("bin/app").exists());

    // git: a branch, update, --locked, --offline, fetch
    let lib = t.join("gitlib");
    write(&lib.join("bolt.toml"), "[package]\nname = \"gitlib\"\nversion = \"1.0.0\"\n");
    write(&lib.join("lib/g.volt"), "public fn which() -> str { return \"v1\"; }\n");
    e.git(&lib, &["init", "-q"]);
    e.git(&lib, &["add", "."]);
    e.git(&lib, &["commit", "-q", "-m", "v1"]);
    let url = format!("file://{}", lib.display());
    e.ok(&app, &["add", "gitlib", "--git", &url, "--branch", "main"]);
    write(&app.join("src/main.volt"), "use std::io;\nfn main() -> void { std::println(\"git {}\", gitlib::which()); }\n");
    assert!(e.ok(&app, &["run"]).contains("git v1"));
    write(&lib.join("lib/g.volt"), "public fn which() -> str { return \"v2\"; }\n");
    e.git(&lib, &["commit", "-q", "-am", "v2"]);
    assert!(e.ok(&app, &["run", "--locked", "--offline"]).contains("git v1"));
    let out = e.ok(&app, &["update"]);
    assert!(out.contains("Updating gitlib"), "{out}");
    assert!(e.ok(&app, &["run"]).contains("git v2"));
    e.ok(&app, &["fetch"]);
    std::fs::remove_file(app.join("bolt.lock")).unwrap();
    assert!(e.fails(&app, &["build", "--locked"]).contains("bolt.lock"));
    let other = t.join("other");
    write(&other.join("bolt.toml"), "[package]\nname = \"other\"\n\n[dependencies]\nnever = { git = \"file:///nonexistent/never\" }\n");
    write(&other.join("src/main.volt"), "fn main() -> void {}\n");
    assert!(e.fails(&other, &["build", "--offline"]).contains("offline"));
    assert!(e.fails(&other, &["build", "--frozen"]).contains("offline"));
}

/// a dependency's export fn taking a trait union: its prebuilt library switches on the tags it saw,
/// so a program attaching another type builds the package from source instead, and says why (T-0601)
#[test]
fn export_fn_union_builds_from_source() {
    let e = Env::new("union");
    let lib = e.tmp.join("takers");
    write(&lib.join("bolt.toml"), "[package]\nname = \"takers\"\nversion = \"0.1.0\"\n");
    write(
        &lib.join("lib/takers.volt"),
        "public trait spin {\n    fn turn(this) -> i32;\n}\npublic struct one { }\nattach spin -> one {\n    fn turn(this) -> i32 { return 1; }\n}\nexport fn spun(x: spin) -> i32 {\n    return x.turn() * 10;\n}\npublic fn plain() -> i32 { return 5; }\n",
    );
    // a dependency naming takers: its library refers to takers's symbols, so it's built from source too
    let users = e.tmp.join("users");
    write(&users.join("bolt.toml"), "[package]\nname = \"users\"\nversion = \"0.1.0\"\n\n[dependencies]\ntakers = { path = \"../takers\" }\n");
    write(&users.join("lib/users.volt"), "public fn more() -> i32 { return takers::plain() + 1; }\n");
    let app = e.tmp.join("app");
    write(&app.join("bolt.toml"), "[package]\nname = \"app\"\nversion = \"0.1.0\"\n\n[dependencies]\ntakers = { path = \"../takers\" }\nusers = { path = \"../users\" }\n");
    write(
        &app.join("src/main.volt"),
        "use std::io;\nstruct big {\n    a: i64;\n    b: i64;\n    c: i64;\n}\nattach takers::spin -> big {\n    fn turn(this) -> i32 { return @cast<i32>(this.a + this.b + this.c); }\n}\nfn main() -> void {\n    val b: big = { a: 1, b: 2, c: 4 };\n    val o: takers::one = {};\n    std::println(\"spun {} {} {} {}\", takers::spun(b), takers::spun(o), takers::plain(), users::more());\n}\n",
    );
    let out = e.ok(&app, &["run"]);
    assert!(out.contains("spun 70 10 5 6"), "{out}");
    assert!(out.contains("takers's library isn't used: its export fn 'spun' takes or gives a trait union"), "{out}");
    assert!(out.contains("users's library isn't used: it uses takers, which is built from source"), "{out}");
}

/// bolt run --backtrace builds with voltc --backtrace: a panic lists the calls that led to it (and
/// a plain debug build's panic says how to get them)
#[test]
fn run_backtrace() {
    let e = Env::new("backtrace");
    let app = e.tmp.join("app");
    write(&app.join("bolt.toml"), "[package]\nname = \"app\"\nversion = \"0.1.0\"\n");
    write(&app.join("src/main.volt"), "fn deep(n: i32) -> i32 {\n    if (n == 0) {\n        @panic(\"bottom\");\n    }\n    return deep(n - 1);\n}\nfn main() -> void {\n    deep(2);\n}\n");
    let plain = e.fails(&app, &["run"]);
    assert!(plain.contains("panic: bottom") && plain.contains("note: build with --backtrace"), "{plain}");
    let traced = e.fails(&app, &["run", "--backtrace"]);
    assert!(traced.contains("panic: bottom") && traced.contains("  in deep, called from") && traced.contains("main.volt:5:12") && traced.contains("main.volt:8:5") && traced.contains("  in main"), "{traced}");
}

/// words, options and values a command has no use for are errors that say so, not skipped over; and a
/// reader that stops early (bolt help | head) is no reason to crash
#[test]
fn command_line_mistakes() {
    let e = Env::new("mistakes");
    let app = e.tmp.join("app");
    write(&app.join("bolt.toml"), "[package]\nname = \"app\"\n");
    write(&app.join("src/main.volt"), "fn main() -> void {}\n");
    for (args, why) in [
        (&["run", "foo"][..], "after --"),
        (&["check", "foo"], "doesn't take 'foo'"),
        (&["test", "a", "b"], "doesn't take 'b'"),
        (&["test", "--", "x"], "-- is for run and hot"),
        (&["build", "--release=false"], "--release takes no value"),
        (&["build", "--target-dir="], "--target-dir needs a value"),
        (&["build", "--message-format", "xml"], "human, short or json"),
        (&["build", "-Dmode"], "-Dmode=VALUE"),
        (&["install", "app"], "--path DIR"),
        (&["new", "x", "y"], "doesn't take 'y'"),
        (&["new", "x", "--vcs", "svn"], "--vcs takes git or none"),
        (&["clean", "--target-dir", "src"], "isn't a directory bolt built in"),
        (&["add", "--path", "../x", "--git", "../y"], "--path DIR, or --git URL"),
        (&["nope"], "no command 'nope'"),
    ] {
        let err = e.fails(&app, args);
        assert!(err.contains(why) && !err.contains("panicked"), "bolt {}: {err}", args.join(" "));
    }
    assert!(app.join("src/main.volt").is_file(), "bolt clean --target-dir src took the sources");
    let mut c = e.command(&app, &["help"]).stdout(Stdio::piped()).stderr(Stdio::piped()).spawn().unwrap();
    drop(c.stdout.take());
    let err = String::from_utf8_lossy(&c.wait_with_output().unwrap().stderr).to_string();
    assert!(!err.contains("panicked"), "{err}");
}

/// a mistake in bolt.toml is reported with where it is and what would be right
#[test]
fn manifest_mistakes() {
    let e = Env::new("manifest");
    let app = e.tmp.join("app");
    write(&app.join("src/main.volt"), "fn main() -> void {}\n");
    write(&app.join("tests/both.volt"), "fn main() -> void {}\n");
    let toml = app.join("bolt.toml");
    for (text, why) in [
        ("[package\n", "line 1, column 9: expected ]"),
        ("name = \"app\"\n", "unknown key 'name'"),
        ("[package]\nname = \"app\"\nname = \"b\"\n", "line 3, column 1: 'name' is set twice"),
        ("[package]\nname = \"fn\"\n", "a word of the language"),
        ("[package]\nname = \"std\"\n", "the standard library's"),
        ("[package]\nname = \"app\"\n[bin]\nname = \"x\"\n", "[[bin]]"),
        ("[package]\nname = \"app\"\n[[bin]]\nname = \"deps\"\n", "can't be called 'deps'"),
        ("[package]\nname = \"app\"\n[[bin]]\nname = \"../x\"\n", "can only have letters"),
        ("[package]\nname = \"app\"\n[[bin]]\nname = \"x\"\n[[bin]]\nname = \"x\"\n", "two [[bin]]"),
        ("[package]\nname = \"app\"\ndefault-run = \"zz\"\n", "'zz'"),
        ("[package]\nname = \"app\"\n[lib]\npath = \"gone\"\n", "there's no gone"),
        ("[package]\nname = \"app\"\n[profile.\"../../x\"]\ninherits = \"dev\"\n", "a profile's name"),
        ("[package]\nname = \"app\"\n[dependencies]\n\"../x\" = { path = \"..\" }\n", "has to be a Volt name"),
        ("[package]\nname = \"app\"\n[dependencies]\nx = { path = \"src\" }\n", "has no bolt.toml"),
        ("[workspace]\nmembers = [\"gone\"]\n", "member 'gone' has no bolt.toml"),
    ] {
        write(&toml, text);
        let err = e.fails(&app, &["tree"]);
        assert!(err.contains(why) && !err.contains("panicked"), "{text}: {err}");
    }
    // a directory of data under tests/ is no test
    write(&toml, "[package]\nname = \"app\"\n");
    write(&app.join("tests/data/input.txt"), "x\n");
    let out = e.ok(&app, &["test"]);
    assert!(out.contains("test both ... ok") && out.contains("1 passed; 0 failed"), "{out}");
}

/// what a build is made of decides whether it's made again: a source removed or put back older, a C
/// header, the C compiler; and nothing else does
#[test]
fn rebuilds_what_changed() {
    let e = Env::new("fresh");
    let lib = e.tmp.join("lib");
    write(&lib.join("bolt.toml"), "[package]\nname = \"parts\"\n");
    write(&lib.join("lib/a.volt"), "public fn a() -> i32 { return 1; }\n");
    write(&lib.join("lib/b.volt"), "public fn b() -> i32 { return 1; }\n");
    let app = e.tmp.join("app");
    write(&app.join("bolt.toml"), "[package]\nname = \"app\"\n[dependencies]\nparts = { path = \"../lib\" }\n[build]\nfiles = [\"build.volt\"]\n");
    write(&app.join("build.volt"), "use std::io;\nfn main() -> void {\n    std::println(\"build file runs\");\n    bolt::c_source(\"c src/k.c\");\n}\n");
    write(&app.join("c src/k.c"), "#include \"k.h\"\nint k(void) { return K; }\n");
    write(&app.join("c src/k.h"), "#define K 1\n");
    write(&app.join("src/main.volt"), "use std::io;\nextern \"C\" fn k() -> i32;\nfn main() -> void { std::println(\"sum {}\", parts::a() * 100 + parts::b() * 10 + k()); }\n");
    // a test and a type check get the build file's C code as the program does
    write(&app.join("tests/k.volt"), "extern \"C\" fn k() -> i32;\nfn main() -> i32 { return k() - 1; }\n");

    let out = e.ok(&app, &["run"]);
    assert!(out.contains("sum 111") && out.matches("build file runs").count() == 1, "{out}");
    let out = e.ok(&app, &["run", "--color", "always"]);
    assert!(out.contains("sum 111") && !out.contains("Compiling"), "{out}");
    assert!(e.ok(&app, &["test"]).contains("test k ... ok"));
    e.ok(&app, &["check", "--all-targets"]);

    write(&app.join("c src/k.h"), "#define K 2\n");
    assert!(e.ok(&app, &["run"]).contains("sum 112"));
    // an older file in a source's place (a checkout, cp -p, an unpacked archive)
    let old = lib.join("a.old");
    write(&old, "public fn a() -> i32 { return 3; }\n");
    let year_2001 = std::time::UNIX_EPOCH + std::time::Duration::from_secs(1_000_000_000);
    std::fs::File::options().write(true).open(&old).unwrap().set_modified(year_2001).unwrap();
    std::fs::rename(&old, lib.join("lib/a.volt")).unwrap();
    assert!(e.ok(&app, &["run"]).contains("sum 312"));
    std::fs::remove_file(lib.join("lib/b.volt")).unwrap();
    let err = e.fails(&app, &["run"]);
    assert!(err.contains("unknown name 'b'"), "{err}");
    write(&lib.join("lib/b.volt"), "public fn b() -> i32 { return 4; }\n");
    assert!(e.ok(&app, &["run"]).contains("sum 342"));
    // CPATH is where the C compiler looks for headers
    let o = e.command(&app, &["build"]).env("CPATH", e.tmp.join("elsewhere")).output().unwrap();
    assert!(ok(o, "bolt build (CPATH)").contains("Compiling app"));
}

/// the git cache mends itself: checkouts cut short or removed are made again, branches renamed or
/// force-pushed upstream are followed, and a relative url is relative to its bolt.toml
#[test]
fn git_dependencies_survive() {
    let e = Env::new("git");
    let lib = e.tmp.join("glib");
    write(&lib.join("bolt.toml"), "[package]\nname = \"glib\"\nversion = \"1.0.0\"\n");
    write(&lib.join("lib/a.volt"), "public fn v() -> str { return \"one\"; }\n");
    e.git(&lib, &["init", "-q"]);
    e.git(&lib, &["add", "."]);
    e.git(&lib, &["commit", "-q", "-m", "one"]);
    e.git(&lib, &["branch", "topic"]);
    let app = e.tmp.join("app");
    let manifest = |dep: &str| write(&app.join("bolt.toml"), &format!("[package]\nname = \"app\"\n[dependencies]\nglib = {{ {dep} }}\n"));
    manifest("git = \"../glib\"");
    write(&app.join("src/main.volt"), "use std::io;\nfn main() -> void { std::println(\"glib {}\", glib::v()); }\n");

    // from a subdirectory, and inside a git hook, whose GIT_DIR is another repository's
    let hook = e.tmp.join("hook");
    std::fs::create_dir_all(&hook).unwrap();
    e.git(&hook, &["init", "-q"]);
    let o = e.command(&app.join("src"), &["run"]).env("GIT_DIR", hook.join(".git")).env("GIT_INDEX_FILE", hook.join(".git/index")).output().unwrap();
    assert!(ok(o, "bolt run in a hook").contains("glib one"));
    assert!(!hook.join(".git/index").exists(), "bolt's git wrote in the hook's repository");

    let checkouts = e.tmp.join("cache/git/checkouts");
    let checkout = || std::fs::read_dir(&checkouts).unwrap().flatten().map(|d| d.path()).find(|p| p.is_dir()).unwrap();
    // cut short: files are missing and nothing says it was finished
    let co = checkout();
    std::fs::remove_file(co.join("lib/a.volt")).unwrap();
    std::fs::remove_file(format!("{}.ok", co.display())).unwrap();
    assert!(e.ok(&app, &["run"]).contains("glib one"));
    std::fs::remove_dir_all(&checkouts).unwrap();
    assert!(e.ok(&app, &["run"]).contains("glib one"));

    // upstream: topic becomes topic/x (git keeps no file and directory of one name), and the default
    // branch another
    e.git(&lib, &["branch", "-q", "-D", "topic"]);
    e.git(&lib, &["branch", "topic/x"]);
    e.git(&lib, &["branch", "-m", "main", "trunk"]);
    write(&lib.join("lib/a.volt"), "public fn v() -> str { return \"two\"; }\n");
    e.git(&lib, &["commit", "-q", "-am", "two"]);
    e.ok(&app, &["update"]);
    assert!(e.ok(&app, &["run"]).contains("glib two"));

    for (dep, why) in [("rev = \"nope\"", "has no revision 'nope'"), ("branch = \"nope\"", "has no branch 'nope'"), ("tag = \"nope\"", "has no tag 'nope'")] {
        manifest(&format!("git = \"../glib\", {dep}"));
        let err = e.fails(&app, &["build"]);
        assert!(err.contains(why), "{err}");
    }
    manifest("git = \"../glib\"");
    for text in ["<<<<<<< HEAD\n", "[[git]]\nurl = \"x\"\nrev = \"\"\ncommit = \"é1234567890ab\"\n", "[[git]]\nurl = \"x\"\nrev = \"\"\ncommit = \"--upload-pack=x\"\n"] {
        write(&app.join("bolt.lock"), text);
        let err = e.fails(&app, &["build"]);
        assert!(err.contains("bolt.lock is damaged") && err.contains("delete it"), "{err}");
    }
}

/// two members of a workspace can have a test of the same name: both run, each its own
#[test]
fn members_with_the_same_tests() {
    let e = Env::new("same");
    write(&e.tmp.join("bolt.toml"), "[workspace]\nmembers = [\"*\"]\n");
    for (name, code) in [("one", 0), ("two", 3)] {
        write(&e.tmp.join(name).join("bolt.toml"), &format!("[package]\nname = \"{name}\"\n"));
        write(&e.tmp.join(name).join("lib/l.volt"), "test \"block\" {\n}\n");
        write(&e.tmp.join(name).join("tests/basic.volt"), &format!("fn main() -> i32 {{ return {code}; }}\n"));
    }
    let o = e.run(&e.tmp, &["test", "--workspace"]);
    let out = String::from_utf8_lossy(&o.stdout).to_string();
    assert!(!o.status.success() && out.contains("test basic ... ok") && out.contains("test basic ... FAILED (exit code 3)") && out.contains("3 passed; 1 failed"), "{out}{}", String::from_utf8_lossy(&o.stderr));
}

/// a dependency's own dev-dependencies are nothing to do with the packages using it
#[test]
fn dependency_with_dev_dependencies() {
    let e = Env::new("devdeps");
    write(&e.tmp.join("geo/bolt.toml"), "[package]\nname = \"geo\"\n[dev-dependencies]\ngone = { path = \"../gone\" }\n");
    write(&e.tmp.join("geo/lib/geo.volt"), "public fn one() -> i32 { return 1; }\n");
    write(&e.tmp.join("app/bolt.toml"), "[package]\nname = \"app\"\n[dependencies]\ngeo = { path = \"../geo\" }\n");
    write(&e.tmp.join("app/src/main.volt"), "use std::io;\nfn main() -> void { std::println(\"geo {}\", geo::one()); }\n");
    assert!(e.ok(&e.tmp.join("app"), &["run"]).contains("geo 1"));
}

/// add and remove change just their entry, however the file is written
#[test]
fn edits_manifests_in_place() {
    let e = Env::new("edit");
    let ws = e.tmp.join("ws");
    write(&ws.join("bolt.toml"), "[workspace]\nmembers = [\"app\", \"libs/geo\"]\n");
    write(&ws.join("libs/geo/bolt.toml"), "[package]\nname = \"geo\"\nversion = \"0.2.0\"\n");
    write(&ws.join("libs/geo/lib/geo.volt"), "public fn one() -> i32 { return 1; }\n");
    write(&ws.join("app/src/main.volt"), "fn main() -> void {}\n");
    let toml = ws.join("app/bolt.toml");
    let p = "[package]\nname = \"app\"\n";
    let geo = "geo = { path = \"../libs/geo\" }";
    let add = &["add", "-p", "app", "--path", "libs/geo"][..];
    let remove = &["remove", "-p", "app", "geo"][..];
    // (the path is as the package sees it, not as typed from the workspace's root)
    for (before, args, after) in [
        (format!("{p}[dependencies]  # deps\n\n[features]\n"), add, format!("{p}[dependencies]  # deps\n{geo}\n\n[features]\n")),
        (format!("{p}[dependencies]"), add, format!("{p}[dependencies]\n{geo}\n")),
        (format!("{p}[dependencies]\ngeo = {{ path = \"../libs/geo\", features = [\n] }} # keep\n[features]\n"), add, format!("{p}[dependencies]\n{geo} # keep\n[features]\n")),
        (format!("{p}[dependencies]\n\"geo\" = {{ path = \"../libs/geo\" }}\n"), remove, format!("{p}[dependencies]\n")),
        (format!("{p}[dependencies]\ngeo.path = \"../libs/geo\"\ngeo.version = \"0.2\"\n"), remove, format!("{p}[dependencies]\n")),
        (format!("dependencies.{geo}\n{p}"), remove, p.to_string()),
        (format!("{p}[dependencies]\n").replace('\n', "\r\n"), add, format!("{p}[dependencies]\n{geo}\n").replace('\n', "\r\n")),
    ] {
        write(&toml, &before);
        e.ok(&ws, args);
        assert_eq!(std::fs::read_to_string(&toml).unwrap(), after, "{} on\n{before}", args.join(" "));
    }
    let table = format!("{p}[dependencies.geo]\npath = \"../libs/geo\"\n");
    write(&toml, &table);
    assert!(e.fails(&ws, remove).contains("[dependencies.geo] table"));
    assert_eq!(std::fs::read_to_string(&toml).unwrap(), table);
    // new refuses names code couldn't say, and init leaves the code that's there alone
    assert!(e.fails(&e.tmp, &["new", "struct"]).contains("a word of the language"));
    let had = e.tmp.join("had");
    write(&had.join("src/app.volt"), "fn main() -> void {}\n");
    write(&had.join(".gitignore"), "*.o");
    e.ok(&had, &["init"]);
    assert!(!had.join("src/main.volt").exists());
    assert_eq!(std::fs::read_to_string(had.join(".gitignore")).unwrap(), "*.o\n/target\n");
    e.ok(&had, &["run"]);
}

/// spaces, other alphabets and links that loop in the paths; several bolts at once in a directory; a
/// --target-dir given from a subdirectory
#[test]
fn awkward_directories() {
    let e = Env::new("awkward");
    let app = e.tmp.join("sp ace ünï/app");
    write(&app.join("bolt.toml"), "[package]\nname = \"app\"\n");
    write(&app.join("lib/hi.volt"), "public fn hi() -> str { return \"hi\"; }\n");
    write(&app.join("src/main.volt"), "use std::io;\nfn main() -> void { std::println(\"{} {}\", app::hi(), std::process::arg(1) ?? \"-\"); }\n");
    write(&app.join("tests/t.volt"), "fn main() -> void {}\n");
    #[cfg(unix)]
    std::os::unix::fs::symlink(".", app.join("src/loop")).unwrap();
    let together: Vec<_> = (0..3).map(|_| e.command(&app, &["build"]).stdout(Stdio::piped()).stderr(Stdio::piped()).spawn().unwrap()).collect();
    let outs: Vec<String> = together.into_iter().map(|c| ok(c.wait_with_output().unwrap(), "bolt build beside others")).collect();
    assert_eq!(outs.iter().filter(|o| o.contains("Compiling app")).count(), 1, "{}", outs.join("---\n"));
    assert!(e.ok(&app, &["run", "--", "a b"]).contains("hi a b"));
    let out = e.ok(&app.join("src"), &["test", "--target-dir", "../out"]);
    assert!(out.contains("test t ... ok"), "{out}");
    e.ok(&app, &["clean", "--target-dir", "out"]);
    assert!(!app.join("out").exists() && app.join("target/debug").is_dir());
    // no git dependencies, no need of a place to clone them
    let o = e.command(&app, &["build"]).env_remove("BOLT_HOME").env_remove("XDG_CACHE_HOME").env_remove("HOME").env_remove("USERPROFILE").output().unwrap();
    ok(o, "bolt build without a home");
    // tree and metadata only read: no target/ comes from asking
    e.ok(&app, &["clean"]);
    e.ok(&app, &["tree"]);
    e.ok(&app, &["metadata"]);
    assert!(!app.join("target").exists());
}

/// a program a signal ended gives the status a shell would, and says which signal
#[cfg(unix)]
#[test]
fn run_reports_signals() {
    let e = Env::new("signal");
    write(&e.tmp.join("bolt.toml"), "[package]\nname = \"app\"\n");
    write(&e.tmp.join("src/main.volt"), "extern \"C\" fn abort() -> void;\nfn main() -> void { abort(); }\n");
    let o = e.run(&e.tmp, &["run"]);
    let err = String::from_utf8_lossy(&o.stderr);
    assert!(o.status.code() == Some(134) && err.contains("signal 6"), "{:?} {err}", o.status);
}
