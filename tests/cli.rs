// voltc's command line: what each misuse says and its exit code, --help and the docs naming the same
// commands and options, files a build must not write over, and paths with spaces, quotes and accents.
mod common;
use std::path::{Path, PathBuf};
use std::process::{Command, Output};

const ROOT: &str = env!("CARGO_MANIFEST_DIR");
const HELLO: &str = "use std::io;\n\nfn main() -> void {\n    std::println(\"hi\");\n}\n";

/// an empty directory of this test's own
fn dir(name: &str) -> PathBuf {
    let d = Path::new(env!("CARGO_TARGET_TMPDIR")).join("cli").join(name);
    let _ = std::fs::remove_dir_all(&d);
    std::fs::create_dir_all(&d).unwrap();
    d
}

fn voltc(at: &Path, args: &[&str]) -> Output {
    Command::new(common::voltc()).args(args).current_dir(at).env("VOLT_STD", Path::new(ROOT).join("std")).output().unwrap()
}

fn text(bytes: &[u8]) -> String {
    String::from_utf8_lossy(bytes).replace("\r\n", "\n")
}

#[test]
fn help_and_version() {
    let d = dir("help");
    for a in ["--help", "-h", "help"] {
        let o = voltc(&d, &[a]);
        assert_eq!(o.status.code(), Some(0), "voltc {a}");
        assert!(text(&o.stdout).starts_with("usage: voltc <command>") && o.stderr.is_empty(), "voltc {a} prints its help on stdout");
    }
    assert_eq!(text(&voltc(&d, &["check", "--help"]).stdout), text(&voltc(&d, &["--help"]).stdout));
    let v = voltc(&d, &["--version"]);
    assert_eq!((v.status.code(), text(&v.stdout)), (Some(0), format!("voltc {}\n", env!("CARGO_PKG_VERSION"))));
    // (its own package says the same)
    let toml = std::fs::read_to_string(concat!(env!("CARGO_MANIFEST_DIR"), "/voltc/bolt.toml")).unwrap();
    assert!(toml.contains(concat!("version = \"", env!("CARGO_PKG_VERSION"), "\"")), "{toml}");
    // without a command it's a mistake: the same text, on stderr
    let none = voltc(&d, &[]);
    assert_eq!(none.status.code(), Some(2));
    assert!(none.stdout.is_empty() && text(&none.stderr).starts_with("usage: voltc <command>"));
}

/// every option and command --help lists is in commands.md, and every one there is in --help
#[test]
fn docs_list_what_help_does() {
    let words = |s: &str| -> std::collections::BTreeSet<String> {
        s.split(|c: char| !(c.is_ascii_alphanumeric() || c == '-')).filter(|w| w.starts_with("--") && w.len() > 2).map(str::to_string).collect()
    };
    let help = text(&voltc(&dir("docs"), &["--help"]).stdout);
    let page = std::fs::read_to_string(Path::new(ROOT).join("site/src/content/docs/voltc/commands.md")).unwrap();
    let (h, p) = (words(&help), words(&page));
    let undocumented: Vec<_> = h.difference(&p).collect();
    assert!(undocumented.is_empty(), "in voltc --help, not in commands.md: {undocumented:?}");
    for line in help.lines().skip_while(|l| *l != "commands:").skip(1).take_while(|l| *l != "options:") {
        let Some(cmd) = line.strip_prefix("  ").filter(|l| !l.starts_with(' ')).and_then(|l| l.split(' ').next()) else { continue };
        assert!(page.contains(&format!("voltc {cmd}")), "commands.md doesn't describe voltc {cmd}");
    }
}

#[test]
fn misuse_says_what_is_wrong() {
    let d = dir("misuse");
    std::fs::write(d.join("ok.volt"), HELLO).unwrap();
    std::fs::create_dir(d.join("sub")).unwrap();
    for (args, code, want) in [
        (&["bogus"][..], 2, "unknown command 'bogus'"),
        (&["chekc", "ok.volt"], 2, "did you mean 'check'?"),
        (&["ok.volt"], 2, "the command comes first: voltc run ok.volt"),
        (&["--release", "build", "ok.volt"], 2, "the command comes before the options"),
        (&["check"], 2, "check needs a .volt file"),
        (&["doc"], 2, "doc needs a package's name"),
        (&["check", "ok.volt", "--std"], 2, "--std needs a value"),
        (&["parse", "ok.volt"], 2, "parse needs --sexp"),
        (&["check", "ok.volt", "--releese"], 1, "unknown option '--releese' (did you mean '--release'?)"),
        (&["check", "ok.volt", "--release=1"], 1, "--release takes no value"),
        (&["check", "ok.volt", "--error-limit", "-1"], 1, "--error-limit takes a number (0: no limit), not '-1'"),
        (&["check", "ok.volt", "--message-format", "xml"], 1, "--message-format takes human, short or json, not 'xml'"),
        (&["check", "ok.volt", "--color=blue"], 1, "--color takes auto, always or never, not 'blue'"),
        (&["check", "ok.volt", "--cfg", ""], 1, "--cfg wants KEY or KEY=VALUE"),
        // (before the missing name, and the package's own errors)
        (&["bindings", "--lang", "cobol"], 1, "--lang takes c, cpp, rust, zig, python, pyi, csharp, java, go, lua, dart, swift, kotlin, ruby, node, js, ts or json, not 'cobol'"),
        (&["bindings", "std", "--lang", "luaa"], 1, "not 'luaa' (did you mean 'lua'?)"),
        (&["check", "nope.volt"], 1, "can't read nope.volt: no such file or directory"),
        (&["check", "sub"], 1, "sub is a directory: name its files, sub/*.volt"),
        (&["build", "ok.volt", "add.c"], 1, "add.c isn't Volt: --cc add.c passes it to the C compiler and linker"),
        (&["build", "ok.volt", "-o", "nodir/ok"], 1, "there's no directory nodir"),
        (&["build", "ok.volt", "-o", "sub"], 1, "the output, sub, is a directory"),
        (&["build", "ok.volt", "-o", "ok.volt"], 1, "would replace a source file"),
    ] {
        let o = voltc(&d, args);
        let err = text(&o.stderr);
        assert!(o.status.code() == Some(code) && err.contains(want), "voltc {args:?}: want exit {code} and \"{want}\", got {:?} and:\n{err}", o.status.code());
        assert!(err.lines().count() == 1, "voltc {args:?} says it in one line:\n{err}");
    }
    assert_eq!(std::fs::read_to_string(d.join("ok.volt")).unwrap(), HELLO);
}

/// the C backend's OUT.c goes beside the program, unless a C file of the user's is there
#[test]
fn build_keeps_a_c_file() {
    let d = dir("keep_c");
    let mine = "int main(void) { return 7; }\n";
    std::fs::write(d.join("app.volt"), HELLO).unwrap();
    std::fs::write(d.join("app.c"), mine).unwrap();
    // (the second time the first's own program is there)
    for _ in 0..2 {
        let o = voltc(&d, &["build", "app.volt", "--backend", "c"]);
        assert!(o.status.success(), "{}", text(&o.stderr));
        assert_eq!(std::fs::read_to_string(d.join("app.c")).unwrap(), mine);
    }
    assert_eq!(text(&Command::new(d.join("app").with_extension(std::env::consts::EXE_EXTENSION)).output().unwrap().stdout), "hi\n");
}

#[test]
fn paths_with_spaces_quotes_and_accents() {
    // (Windows' own calls take the path in the system's code page, and " can't be in one)
    let names: &[&str] = if cfg!(windows) { &["my app"] } else { &["my app", "it's \"q\" $x", "ünï 日本"] };
    let d = dir("paths");
    for n in names {
        let sub = d.join(n);
        std::fs::create_dir_all(&sub).unwrap();
        std::fs::write(sub.join(format!("{n}.volt")), HELLO).unwrap();
        for backend in ["c", "llvm"] {
            let src = format!("{n}/{n}.volt");
            let o = voltc(&d, &["run", &src, "--backend", backend]);
            assert_eq!((o.status.code(), text(&o.stdout)), (Some(0), "hi\n".into()), "{src}, {backend}: {}", text(&o.stderr));
            let o = voltc(&d, &["build", &src, "--backend", backend]);
            assert!(o.status.success() && sub.join(n).with_extension(std::env::consts::EXE_EXTENSION).is_file(), "{src}, {backend}: {}", text(&o.stderr));
        }
    }
}

/// json: one valid object a line, whatever is in the source or the file's name, and for errors about
/// the command line too
#[test]
fn json_is_json() {
    let d = dir("json");
    std::fs::write(d.join("latin1.volt"), b"fn main() -> void {\n    val x: i32 = \"\xe9 \\t \x01\";\n}\n").unwrap();
    std::fs::write(d.join("byte.volt"), b"fn main() -> void {\n    val x = \xe9;\n}\n").unwrap();
    for (args, want) in [(&["check", "latin1.volt"][..], "expected i32, found str"), (&["check", "byte.volt"], "unexpected byte 0xE9"), (&["check", "nope.volt"], "can't read nope.volt")] {
        let mut a = args.to_vec();
        a.extend(["--message-format", "json"]);
        let o = voltc(&d, &a);
        assert_eq!(o.status.code(), Some(1));
        let err = std::str::from_utf8(&o.stderr).expect("JSON is UTF-8");
        assert!(err.contains(want), "{args:?}: {err}");
        for l in err.lines() {
            assert!(l.starts_with("{\"severity\":\"error\",\"message\":\"") && l.ends_with('}') && !l.chars().any(|c| c.is_control()), "{args:?}: {l}");
        }
    }
}

/// $CC that isn't there is what the error is about
/// a directory in a package that can't be read is named, and the rest is still checked
#[cfg(unix)]
#[test]
fn unreadable_directory_is_named() {
    use std::os::unix::fs::PermissionsExt;
    let d = dir("unreadable");
    std::fs::create_dir_all(d.join("pkg/secret")).unwrap();
    std::fs::write(d.join("pkg/a.volt"), "public fn f() -> i32 {\n    return 1;\n}\n").unwrap();
    std::fs::write(d.join("app.volt"), "fn main() -> i32 {\n    return lib::f();\n}\n").unwrap();
    let mode = |m| std::fs::set_permissions(d.join("pkg/secret"), std::fs::Permissions::from_mode(m)).unwrap();
    mode(0o000);
    // (root reads it anyway, and then there's nothing to say)
    let said = std::fs::read_dir(d.join("pkg/secret")).is_err();
    let plain = voltc(&d, &["check", "app.volt", "--pkg", "lib=pkg"]);
    let json = voltc(&d, &["check", "app.volt", "--pkg", "lib=pkg", "--message-format", "json"]);
    mode(0o755);
    assert_eq!(plain.status.code(), Some(0), "{}", text(&plain.stderr));
    assert_eq!(text(&plain.stderr), if said { "voltc: can't read the directory pkg/secret: what's in it is left out\n" } else { "" });
    let warned = text(&json.stderr);
    assert_eq!(warned.starts_with('{') && warned.contains("\"warning\"") && warned.contains("pkg/secret"), said, "{warned}");
}

#[test]
fn missing_c_compiler() {
    let d = dir("no_cc");
    std::fs::write(d.join("ok.volt"), HELLO).unwrap();
    for backend in ["c", "llvm"] {
        let o = Command::new(common::voltc()).args(["build", "ok.volt", "--backend", backend]).current_dir(&d).env("VOLT_STD", Path::new(ROOT).join("std")).env("CC", "no-such-cc").output().unwrap();
        assert!(o.status.code() == Some(1) && text(&o.stderr).contains("can't run the C compiler 'no-such-cc', which $CC names"), "{backend}: {}", text(&o.stderr));
    }
}
