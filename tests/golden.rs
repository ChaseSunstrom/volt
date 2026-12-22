// Golden tests. tests/run/*.volt and examples/*.volt: compiled and run, stdout must equal the `// expect: ` lines
// (and exit code the `// exit: N` line, default 0, or one of `// exit: N|M`; `// flags: --release` passes flags; each `// expect-stderr: ` line must be
// in stderr, each `// reject-stderr: ` line must not; `// os: linux` runs it only on the systems named). tests/fail/*.volt: `voltc check` must fail with every `// error: ` substring in its stderr (and no `// reject-stderr: ` one).
// voltc is stage 1: voltc/src built by the bootstrap compiler.
mod common;
use std::path::{Path, PathBuf};
use std::process::Command;

/// the text after each `// key:` line of src (one leading space dropped)
fn directives(src: &str, key: &str) -> Vec<String> {
    let tag = format!("// {key}:");
    src.lines()
        .filter_map(|l| l.trim_start().strip_prefix(&tag).map(|r| r.strip_prefix(' ').unwrap_or(r).to_string()))
        .collect()
}

/// the .volt files directly in dir, sorted (none if it doesn't exist)
fn files(dir: &str) -> Vec<PathBuf> {
    let mut v: Vec<_> = std::fs::read_dir(Path::new(env!("CARGO_MANIFEST_DIR")).join(dir))
        .map(|d| d.filter_map(|e| e.ok().map(|e| e.path())).filter(|p| p.extension().is_some_and(|x| x == "volt")).collect())
        .unwrap_or_default();
    v.sort();
    v
}

/// a program run: its stdout, exit code and what its stderr has to say are its directives'
fn runs_as_said(bin: &Path, f: &Path) -> Option<Result<(), String>> {
    let src = std::fs::read_to_string(f).unwrap();
    if !common::os_ok(&src) {
        return None;
    }
    let want = directives(&src, "expect").join("\n");
    // `// exit: 132|133`: any of them (a trap is SIGILL on x86-64, SIGTRAP on arm64)
    let want_codes: Vec<i32> = directives(&src, "exit").first().map(|s| s.split('|').map(|c| c.trim().parse().unwrap()).collect()).unwrap_or(vec![0]);
    let flags: Vec<String> = directives(&src, "flags").iter().flat_map(|l| l.split_whitespace().map(String::from).collect::<Vec<_>>()).collect();
    // a program that hangs (a release build reading out of bounds can) fails instead of stopping the run
    let out = common::run_for(Command::new(bin).arg("run").arg(f).args(&flags), 120);
    let got = String::from_utf8_lossy(&out.stdout);
    let code = if out.timed_out { 124 } else { out.code.unwrap_or(-1) };
    // Windows ends a crashed program with an NTSTATUS: the code a signal gives elsewhere
    let code = match code as u32 {
        0xC000001D => 132, // an illegal instruction (a trap): SIGILL
        0x80000003 => 133, // a breakpoint: SIGTRAP
        0xC0000409 => 134, // __fastfail, which abort is: SIGABRT
        0xC0000005 => 139, // an access violation: SIGSEGV
        _ => code,
    };
    let err = String::from_utf8_lossy(&out.stderr);
    let err_missing = directives(&src, "expect-stderr").iter().any(|w| !err.contains(w.as_str()))
        || directives(&src, "reject-stderr").iter().any(|w| err.contains(w.as_str()));
    if got.trim_end() == want.trim_end() && want_codes.contains(&code) && !err_missing {
        return Some(Ok(()));
    }
    Some(Err(format!("{}: exit {code} (want {want_codes:?})\n--- want\n{want}\n--- got\n{got}\n--- stderr\n{err}", f.display())))
}

/// a program that must not check: every `// error:` text is in stderr, and no `// reject-stderr:` one
fn fails_as_said(bin: &Path, f: &Path) -> Result<(), String> {
    let src = std::fs::read_to_string(f).unwrap();
    let flags: Vec<String> = directives(&src, "flags").iter().flat_map(|l| l.split_whitespace().map(String::from).collect::<Vec<_>>()).collect();
    let out = Command::new(bin).arg("check").arg(f).args(&flags).output().unwrap();
    let stderr = String::from_utf8_lossy(&out.stderr);
    let wants = directives(&src, "error");
    let rejected = directives(&src, "reject-stderr").iter().any(|w| stderr.contains(w.as_str()));
    if out.status.success() || wants.is_empty() || wants.iter().any(|w| !stderr.contains(w.as_str())) || rejected {
        return Err(format!("{}: want errors {wants:?}\n--- stderr\n{stderr}", f.display()));
    }
    Ok(())
}

#[test]
fn golden() {
    let bin = common::voltc();
    let programs: Vec<PathBuf> = files("tests/run").into_iter().chain(files("examples")).collect();
    let refused = files("tests/fail");
    let mut results: Vec<_> = common::each(&programs, |f| runs_as_said(&bin, f)).into_iter().flatten().collect();
    results.extend(common::each(&refused, |f| fails_as_said(&bin, f)));
    let count = results.len();
    let failures: Vec<String> = results.into_iter().filter_map(Result::err).collect();
    assert!(count > 0 && failures.is_empty(), "{} of {count} golden tests failed:\n\n{}", failures.len(), failures.join("\n\n"));
}

/// test.volt, the language sketch, parses
#[test]
fn spec_sketch_parses() {
    let out = Command::new(common::voltc()).args(["parse", "test.volt", "--sexp"]).current_dir(env!("CARGO_MANIFEST_DIR")).output().unwrap();
    assert!(out.status.success(), "{}", String::from_utf8_lossy(&out.stderr));
}

/// voltc parse --sexp prints the syntax tree of every program the goldens run, which between them use
/// the whole grammar: an item a line, its brackets closed
#[test]
fn parse_prints_every_tree() {
    let bin = common::voltc();
    for f in files("tests/run").into_iter().chain(files("examples")) {
        let out = Command::new(&bin).arg("parse").arg(&f).arg("--sexp").output().unwrap();
        assert!(out.status.success(), "{}: {}", f.display(), String::from_utf8_lossy(&out.stderr));
        let tree = String::from_utf8_lossy(&out.stdout);
        // brackets outside "..." strings
        let (mut depth, mut quoted, mut chars) = (0, false, tree.chars());
        while let Some(c) = chars.next() {
            match c {
                '\\' if quoted => {
                    chars.next();
                }
                '"' => quoted = !quoted,
                '(' | '[' if !quoted => depth += 1,
                ')' | ']' if !quoted => depth -= 1,
                _ => {}
            }
        }
        // (a program that only names another in its flags has none)
        assert!((tree.starts_with('(') || tree.is_empty()) && depth == 0 && !quoted, "{}: the tree isn't whole ({depth} brackets left open):\n{tree}", f.display());
    }
}

/// programs the LLVM backend can't lower (tests/llvm/c_partial_*.volt: a C struct only C can pass by
/// value, through a C function pointer or a Volt fn handed to C) build through C by default, with a
/// note naming the line, and print what they expect. They live outside tests/run, which bolt's
/// bootstrap step runs with --backend llvm
#[test]
fn llvm_falls_back_to_c() {
    let progs: Vec<_> = files("tests/llvm").into_iter().filter(|f| f.file_name().is_some_and(|n| n.to_string_lossy().starts_with("c_partial_"))).collect();
    assert_eq!(progs.len(), 2, "tests/llvm/c_partial_*.volt");
    for f in progs {
        let src = std::fs::read_to_string(&f).unwrap();
        let out = Command::new(common::voltc()).arg("run").arg(&f).output().unwrap();
        let (got, err) = (String::from_utf8_lossy(&out.stdout), String::from_utf8_lossy(&out.stderr));
        let want = directives(&src, "expect").join("\n");
        let notes = directives(&src, "expect-stderr").iter().all(|w| err.contains(w.as_str()));
        assert!(out.status.success() && got.trim_end() == want.trim_end() && notes, "{}:\n--- want\n{want}\n--- got\n{got}\n--- stderr\n{err}", f.display());
    }
}

/// the checker's compile-time layout is each target's: lgen refuses a type whose LLVM size or
/// alignment differs from it (a voltc bug), so tests/llvm/layout_targets.volt (128-bit ints, f64,
/// f128, vectors) builds for the host and every --target; and on i386 (cc -m32 through C, where
/// 8-byte ints and floats are 4-aligned) @sizeof and @alignof at compile time are the C compiler's
#[test]
fn golden_layout_targets() {
    let root = Path::new(env!("CARGO_MANIFEST_DIR"));
    let voltc = |args: &[&str]| Command::new(common::voltc()).args(args).current_dir(root).output().unwrap();
    for target in ["", "thumbv6m-none", "thumbv7em-none", "riscv32-none", "riscv64-none", "aarch64-none", "wasm32-none"] {
        let mut args = vec!["emit-llvm", "tests/llvm/layout_targets.volt"];
        if !target.is_empty() {
            args.extend(["--target", target]);
        }
        let o = voltc(&args);
        assert!(o.status.success(), "layout_targets for {target:?}: {}", String::from_utf8_lossy(&o.stderr));
    }
    // i386's layout at compile time, with no C compiler: layout_i386's comptime check passes with
    // arch=x86 and fails without it
    let i386 = ["tests/llvm/layout_i386.volt", "--no-std", "--cfg", "arch=x86", "--cfg", "pointer_bits=32"];
    let o = voltc(&[&["emit-c"][..], &i386].concat());
    assert!(o.status.success(), "emit-c for i386: {}", String::from_utf8_lossy(&o.stderr));
    let o = voltc(&["emit-c", "tests/llvm/layout_i386.volt", "--no-std"]);
    assert!(!o.status.success() && String::from_utf8_lossy(&o.stderr).contains("not i386's C layout"), "x86-64's layout passed i386's check");
    // the LLVM backend building for this host can't take i386's layout: refused, pointing at C
    let o = voltc(&[&["emit-llvm"][..], &i386].concat());
    let err = String::from_utf8_lossy(&o.stderr);
    assert!(!o.status.success() && err.contains("lays out 'i64' as size 8, align 8 (the checker: size 8, align 4)") && err.contains("--backend c"), "emit-llvm with --cfg arch=x86: {err}");
    let m32 =Command::new("cc").args(["-m32", "-x", "c", "-", "-o", "/dev/null"]).stdin(std::process::Stdio::piped()).spawn().and_then(|mut c| {
        use std::io::Write;
        c.stdin.take().unwrap().write_all(b"#include <stdio.h>\nint main(void) { return printf(\"\"); }\n")?;
        c.wait()
    });
    if !m32.is_ok_and(|s| s.success()) {
        eprintln!("golden_layout_targets: no cc -m32 here, i386's check not run");
        return;
    }
    let o = voltc(&["run", "tests/llvm/layout_i386.volt", "--no-std", "--backend", "c", "--cc", "-m32", "--cfg", "arch=x86", "--cfg", "pointer_bits=32"]);
    let got = String::from_utf8_lossy(&o.stdout);
    assert!(o.status.success() && got == "wide 12 4 / C 12 4\ndbl 16 4 / C 16 4\ni64 4 f64 4\n", "i386's layout:\n{got}{}", String::from_utf8_lossy(&o.stderr));
}

/// a 32-bit program with std on an OS: i386 Linux through C (--cc -m32), where the C library's own
/// structs aren't the 64-bit systems' (files, folders, clocks, socket timeouts) and malloc may align to
/// 8. And a C compiler of the other pointer width is refused, saying what to pass
#[test]
#[cfg(all(target_os = "linux", target_arch = "x86_64"))]
fn hosted_32_bit() {
    let root = Path::new(env!("CARGO_MANIFEST_DIR"));
    let run = |file: &str, args: &[&str]| Command::new(common::voltc()).args(["run", file, "--std", "std", "--backend", "c", "--cfg", "arch=x86", "--cfg", "pointer_bits=32"]).args(args).current_dir(root).output().unwrap();
    let o = run("tests/run/std_net.volt", &[]);
    let err = String::from_utf8_lossy(&o.stderr);
    assert!(!o.status.success() && err.contains("builds for another CPU or pointer width") && err.contains("--cc -m32"), "32-bit C with a 64-bit compiler: {err}");
    let cc = std::env::var("CC").unwrap_or("cc".into());
    let mut c = Command::new(cc);
    c.args(["-m32", "-x", "c", "-", "-lm", "-o", "/dev/null"]).stdin(std::process::Stdio::piped()).stderr(std::process::Stdio::null());
    let m32 = c.spawn().and_then(|mut c| {
        use std::io::Write;
        c.stdin.take().unwrap().write_all(b"#include <stdio.h>\nint main(void) { return printf(\"\"); }\n")?;
        c.wait()
    });
    if !m32.is_ok_and(|s| s.success()) {
        eprintln!("hosted_32_bit: no cc -m32 here, not run");
        return;
    }
    for name in ["std_net", "std_net_edges", "std_os", "std_fs_edges", "std_fs_posix", "std_threads", "simd", "f16_f128_print", "f16_f128_math"] {
        let file = format!("tests/run/{name}.volt");
        let want = directives(&std::fs::read_to_string(root.join(&file)).unwrap(), "expect").join("\n");
        let o = run(&file, &["--cc", "-m32"]);
        let got = String::from_utf8_lossy(&o.stdout);
        assert!(o.status.success() && got.trim_end() == want.trim_end(), "{name} on i386:\n{got}{}", String::from_utf8_lossy(&o.stderr));
    }
}

/// packages precompiled with `voltc lib` and linked: same output as compiling them from source
#[test]
fn std_linked() {
    let bin = common::voltc();
    let root = Path::new(env!("CARGO_MANIFEST_DIR"));
    let dir = Path::new(env!("CARGO_TARGET_TMPDIR")).join(format!("linked-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let voltc = |args: &[&str]| Command::new(&bin).args(args).current_dir(root).output().unwrap();
    let lib = |name: &str| dir.join(format!("lib{name}.a")).to_str().unwrap().to_string();
    let (std_a, geo_a, hold_a, geo2_a) = (lib("std"), lib("geo"), lib("hold"), lib("geo2"));
    let pkgs = ["--pkg", "geo=tests/pkgs/geo", "--pkg", "hold=tests/pkgs/hold", "--pkg", "geo2=tests/pkgs/geo2"];
    let hold_link = format!("hold={hold_a}");
    // geo2 uses hold: built against libhold.a, as bolt builds a dependent (a library build keeps
    // its references to hold, whatever hold's globals hold)
    for (pkg, out, more) in [("std", &std_a, &[][..]), ("geo", &geo_a, &[]), ("hold", &hold_a, &[]), ("geo2", &geo2_a, &["--link", hold_link.as_str()])] {
        let o = voltc(&[&["lib", pkg, "-o", out][..], &pkgs, more].concat());
        let err = String::from_utf8_lossy(&o.stderr);
        assert!(o.status.success() && !err.contains("isn't used"), "voltc lib {pkg}: {err}");
    }
    let prog = "tests/run/packages_linked.volt";
    let want = directives(&std::fs::read_to_string(root.join(prog)).unwrap(), "expect").join("\n");
    let std_link = format!("std={std_a}");
    let geo_link = format!("geo={geo_a}");
    let geo2_link = format!("geo2={geo2_a}");
    // hold twice: one warning
    let links = ["--link", &std_link, "--link", &geo_link, "--link", &hold_link, "--link", &hold_link, "--link", &geo2_link];
    let o = voltc(&[&["run", prog, "--leak-check"][..], &links, &pkgs].concat());
    let got = String::from_utf8_lossy(&o.stdout);
    let err = String::from_utf8_lossy(&o.stderr);
    assert_eq!(got.trim_end(), want.trim_end(), "stderr: {err}");
    assert!(o.status.success());
    // hold's globals hold a trait union, so hold is built from source, and so is geo2, which uses
    // it; voltc says why. std and geo still come from their libraries
    assert_eq!(err.matches("hold's library isn't used: its global 'spare' holds a trait union").count(), 1, "stderr: {err}");
    assert!(err.contains("geo2's library isn't used: it uses hold, which is built from source"), "stderr: {err}");
    assert!(!err.contains("std's library") && !err.contains("geo's library"), "stderr: {err}");
    // a debug library can't go into a release program
    let o = voltc(&[&["run", prog, "--release", "--link", &std_link][..], &pkgs].concat());
    assert!(!o.status.success() && String::from_utf8_lossy(&o.stderr).contains("rebuild it with voltc lib std"));
    let _ = std::fs::remove_dir_all(&dir);
}

/// std::softfloat's quad routines under compiler-rt's names (what LLVM calls for f128): defined for
/// macOS (arm64 and x86-64), whose C runtime has none, and os=none (bare metal, WebAssembly: no C
/// runtime at all), the same set for each, and nowhere else (they'd clash with libgcc's)
#[test]
fn quad_exports() {
    const NAMES: [&str; 30] = ["__addtf3", "__subtf3", "__multf3", "__divtf3", "__negtf2", "__eqtf2", "__netf2", "__lttf2", "__letf2", "__getf2", "__gttf2", "__unordtf2", "__extendhftf2", "__extendsftf2", "__extenddftf2", "__trunctfhf2", "__trunctfsf2", "__trunctfdf2", "__fixtfsi", "__fixtfdi", "__fixtfti", "__fixunstfsi", "__fixunstfdi", "__fixunstfti", "__floatsitf", "__floatditf", "__floattitf", "__floatunsitf", "__floatunditf", "__floatuntitf"];
    let ir = |cfg: &[&str]| {
        let out = Command::new(common::voltc()).args(["emit-llvm", "tests/run/floats_wide.volt", "--std", "std"]).args(cfg).current_dir(env!("CARGO_MANIFEST_DIR")).output().unwrap();
        assert!(out.status.success(), "{}", String::from_utf8_lossy(&out.stderr));
        String::from_utf8_lossy(&out.stdout).into_owned()
    };
    // the quad routines an IR defines: every compiler-rt name with "tf" in it (wasm32's 128-bit
    // integer ones, __multi3 and the like, have none)
    let quad = |ir: &str| -> std::collections::BTreeSet<String> {
        ir.lines().filter(|l| l.starts_with("define")).filter_map(|l| l.split_once("@__")).map(|(_, r)| format!("__{}", r.split('(').next().unwrap())).filter(|n| n.contains("tf")).collect()
    };
    let want: std::collections::BTreeSet<String> = NAMES.iter().map(|n| n.to_string()).collect();
    for arch in ["aarch64", "x86_64"] {
        assert_eq!(quad(&ir(&["--cfg", "os=macos", "--cfg", &format!("arch={arch}")])), want, "{arch} macOS's quad routines");
    }
    let none = quad(&ir(&["--cfg", "os=none", "--cfg", "arch=wasm32"]));
    assert_eq!(none, want, "os=none's quad routines differ from macOS's");
    let win_arm = quad(&ir(&["--cfg", "os=windows", "--cfg", "arch=aarch64"]));
    assert_eq!(win_arm, want, "arm64 Windows' quad routines differ from macOS's");
    // x86-64 Windows has libgcc's (which pass a __float128 as that ABI does, not as LLVM's fp128)
    let win_x64 = quad(&ir(&["--cfg", "os=windows", "--cfg", "arch=x86_64"]));
    assert!(win_x64.is_empty(), "x86-64 Windows defines {win_x64:?}");
    // (Linux named, not the host: on macOS the host is a target that has them)
    let linux = quad(&ir(&["--cfg", "os=linux", "--cfg", "arch=x86_64"]));
    assert!(linux.is_empty(), "Linux defines {linux:?}");
}

/// --target with its linker (ld.lld, wasm-ld) not on PATH says so and how to get it, not that it failed
#[test]
fn target_linker_missing() {
    // (Windows finds voltc.exe's DLLs through PATH, and LLVM's bin holds them beside ld.lld: a PATH
    // without the linker is one voltc can't start from. The message's code is the same everywhere)
    if cfg!(windows) {
        return;
    }
    let tmp =Path::new(env!("CARGO_TARGET_TMPDIR")).join(format!("linker-missing-{}", std::process::id()));
    std::fs::create_dir_all(&tmp).unwrap();
    let prog = tmp.join("bare.volt");
    std::fs::write(&prog, "fn main() -> void {\n    var x: u32 = 1;\n    while (x < 100) {\n        x *= 3;\n    }\n}\n").unwrap();
    for (target, linker) in [("thumbv7m-none", "ld.lld"), ("wasm32-wasi", "wasm-ld")] {
        let o = Command::new(common::voltc()).args(["build"]).arg(&prog).args(["--target", target, "--std"]).arg(Path::new(env!("CARGO_MANIFEST_DIR")).join("std")).arg("-o").arg(tmp.join("out")).env("PATH", "/nonexistent").output().unwrap();
        let err = String::from_utf8_lossy(&o.stderr);
        assert!(!o.status.success() && err.contains(&format!("couldn't run {linker}: it isn't on PATH?")), "--target {target} with no {linker}: {err}");
    }
    let _ = std::fs::remove_dir_all(&tmp);
}

/// a global set from ~ or ! over constants is a constant in the IR, with no constructor to set it
#[test]
fn global_fold_has_no_constructor() {
    let o = Command::new(common::voltc()).args(["emit-llvm", "tests/run/global_fold.volt"]).current_dir(env!("CARGO_MANIFEST_DIR")).output().unwrap();
    assert!(o.status.success(), "{}", String::from_utf8_lossy(&o.stderr));
    let ir = String::from_utf8_lossy(&o.stdout);
    assert!(!ir.contains("llvm.global_ctors"), "global_fold's globals are set by a constructor:\n{ir}");
    // and the C backend writes them (the golden runs use LLVM)
    let src = std::fs::read_to_string(Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/run/global_fold.volt")).unwrap();
    let want = directives(&src, "expect");
    let o = Command::new(common::voltc()).args(["run", "tests/run/global_fold.volt", "--backend", "c"]).current_dir(env!("CARGO_MANIFEST_DIR")).output().unwrap();
    let got = String::from_utf8_lossy(&o.stdout);
    assert!(o.status.success() && got.lines().collect::<Vec<_>>() == want, "global_fold in C printed:\n{got}{}", String::from_utf8_lossy(&o.stderr));
}

/// f128 in C where the compiler has no quad type (arm64 macOS): the C spells every f128 operation
/// volt_q_*, which -DVOLT_SOFT_F128 turns into calls to the quad routines (here libgcc's), so the
/// programs print what they print natively; and arm64 macOS's C compiles, std's quad_rt defining
/// the routines the prelude declares
#[test]
fn f128_soft_c() {
    let root = Path::new(env!("CARGO_MANIFEST_DIR"));
    let voltc_cc = |args: &[&str], cc: &str| Command::new(common::voltc()).args(args).env("CC", cc).current_dir(root).output().unwrap();
    let voltc = |args: &[&str]| voltc_cc(args, "cc");
    let c = voltc(&["emit-c", "tests/run/floats_wide.volt"]);
    assert!(c.status.success(), "{}", String::from_utf8_lossy(&c.stderr));
    let text = String::from_utf8_lossy(&c.stdout);
    let prelude = include_str!("../runtime/prelude.h");
    for op in ["volt_q_mul(", "volt_q_div(", "volt_q_gt(", "volt_q_hex(", "volt_q_from(f16, ", "volt_q_to(f64, ", "volt_f128_to_i64("] {
        assert!(text.matches(op).count() > prelude.matches(op).count(), "floats_wide's C has no {op}");
    }
    // f128_ops through both C compilers, natively and soft (golden runs them all through LLVM), and
    // f128_exact's constants: a native quad type reads volt_q_hex's text, the soft path its bits
    let runs = [("floats_wide", "cc", true), ("softquad", "cc", true), ("f128_ops", "gcc", true), ("f128_ops", "clang", true), ("f128_ops", "gcc", false), ("f128_ops", "clang", false), ("f128_rem", "gcc", true), ("f128_rem", "clang", false), ("f128_exact", "gcc", false), ("f128_exact", "clang", false), ("f128_exact", "clang", true)];
    // Windows: PATH's clang is LLVM's own (MSVC's ABI and libraries) and its gcc another MinGW's, so
    // each runs through $CC, the program's compiler, the way a program builds there: natively on
    // x86-64 (MinGW's __float128), soft on arm64 (no quad type)
    let win_cc = std::env::var("CC").unwrap_or_else(|_| "cc".into());
    for (prog, cc, soft) in runs {
        if cfg!(windows) && cc != "cc" {
            continue;
        }
        let (cc, soft) = if cfg!(windows) { (win_cc.as_str(), cfg!(target_arch = "aarch64")) } else { (cc, soft) };
        let file = format!("tests/run/{prog}.volt");
        let want: Vec<String> = directives(&std::fs::read_to_string(root.join(&file)).unwrap(), "expect");
        let o = voltc_cc(&["run", &file, "--backend", "c", "--cc", if soft { "-DVOLT_SOFT_F128" } else { "-DVOLT_NATIVE" }], cc);
        let got = String::from_utf8_lossy(&o.stdout);
        assert!(o.status.success() && got.lines().collect::<Vec<_>>() == want, "{prog} in C ({cc}, soft {soft}) printed:\n{got}{}", String::from_utf8_lossy(&o.stderr));
    }
    let dir = Path::new(env!("CARGO_TARGET_TMPDIR")).join("f128-soft-c");
    std::fs::create_dir_all(&dir).unwrap();
    for prog in ["floats_wide", "f128_ops"] {
        let mac = voltc(&["emit-c", &format!("tests/run/{prog}.volt"), "--cfg", "os=macos", "--cfg", "arch=aarch64"]);
        assert!(mac.status.success(), "{}", String::from_utf8_lossy(&mac.stderr));
        let (src, obj) = (dir.join(format!("{prog}.c")), dir.join(format!("{prog}.o")));
        std::fs::write(&src, &mac.stdout).unwrap();
        let cc = Command::new(common::llvm_tool("clang")).args(["--target=arm64-apple-macos11", "-ffreestanding", "-w", "-c"]).arg(&src).arg("-o").arg(&obj).output().unwrap();
        assert!(cc.status.success(), "{prog}'s C doesn't compile for arm64 macOS:\n{}", String::from_utf8_lossy(&cc.stderr));
        let nm = Command::new(common::llvm_tool("llvm-nm")).args(["-U", "-j"]).arg(&obj).output().unwrap();
        let defined = String::from_utf8_lossy(&nm.stdout);
        assert!(["___addtf3", "___multf3", "___lttf2", "___extendhftf2"].iter().all(|n| defined.lines().any(|l| l == *n)), "arm64 macOS's C defines no quad routines:\n{defined}");
    }
    let _ = std::fs::remove_dir_all(&dir);
}

/// u128 literals past i128's maximum through the C backend too (golden runs them through LLVM)
#[test]
fn u128_literals_c() {
    let file = "tests/run/u128_literals.volt";
    let root = Path::new(env!("CARGO_MANIFEST_DIR"));
    let o = Command::new(common::voltc()).args(["run", file, "--backend", "c"]).current_dir(root).output().unwrap();
    let got = String::from_utf8_lossy(&o.stdout);
    let want = directives(&std::fs::read_to_string(root.join(file)).unwrap(), "expect").join("\n");
    assert!(o.status.success() && got.trim_end() == want, "u128_literals in C printed:\n{got}{}", String::from_utf8_lossy(&o.stderr));
}

/// the debug info of a debug build names an enum's values, and a tagged union's, optional's, error
/// union's and C union's members, which a debugger showed as "no data fields"
#[test]
fn debug_info_names_enums() {
    let o = Command::new(common::voltc()).args(["emit-llvm", "tests/llvm/debug_info.volt", "--profiler"]).current_dir(env!("CARGO_MANIFEST_DIR")).output().unwrap();
    assert!(o.status.success(), "{}", String::from_utf8_lossy(&o.stderr));
    let ir = String::from_utf8_lossy(&o.stdout);
    let wants = [
        "DW_TAG_enumeration_type, name: \"color\"",
        "!DIEnumerator(name: \"GREEN\", value: 7, isUnsigned: true)",
        "DW_TAG_enumeration_type, name: \"shape::tag\"",
        "!DIEnumerator(name: \"RECT\", value: 2, isUnsigned: true)",
        "DW_TAG_member, name: \"CIRCLE\"",
        "DW_TAG_member, name: \"RECT\"",
        "!DIEnumerator(name: \"BAD\"",
        "DW_TAG_member, name: \"is_some\"",
        "DW_TAG_member, name: \"error\"",
        "DW_TAG_member, name: \"word\"",
        "DW_TAG_member, name: \"real\"",
    ];
    let missing: Vec<_> = wants.iter().filter(|w| !ir.contains(*w)).collect();
    assert!(missing.is_empty(), "debug_info.volt's IR lacks {missing:?}");
}

/// what C leaves undefined and Volt doesn't, through the C backend optimized by each C compiler (which
/// take different liberties with it): the smallest int / -1, a float past an int's range, pointers of
/// different types to the same memory, floats kept wider than their type. Golden runs these through
/// LLVM
#[test]
fn undefined_in_c() {
    let root = Path::new(env!("CARGO_MANIFEST_DIR"));
    for cc in ["cc", "clang"] {
        // (Windows: PATH's clang is LLVM's own, for MSVC's libraries: $CC is the one voltc builds with)
        if cc != "cc" && (cfg!(windows) || Command::new(cc).arg("--version").output().is_err()) {
            continue;
        }
        for prog in ["release_div_min", "cast_float_to_int", "pointer_cast_alias_c", "float_steps", "int_literal_float"] {
            let file = format!("tests/run/{prog}.volt");
            let want = directives(&std::fs::read_to_string(root.join(&file)).unwrap(), "expect").join("\n");
            let mut voltc = Command::new(common::voltc());
            voltc.args(["run", &file, "--backend", "c", "--release"]).current_dir(root);
            if !cfg!(windows) {
                voltc.env("CC", cc);
            }
            let o = voltc.output().unwrap();
            let got = String::from_utf8_lossy(&o.stdout);
            assert!(o.status.success() && got.trim_end() == want, "{prog} in C ({cc} -O2) printed:\n{got}{}", String::from_utf8_lossy(&o.stderr));
        }
    }
}

/// tests/run/strings_multiline.volt saved with Windows line endings prints the same: a \r\n in a
/// multi-line string is a \n
#[test]
fn multiline_strings_crlf() {
    let src = std::fs::read_to_string(Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/run/strings_multiline.volt")).unwrap();
    let dir = Path::new(env!("CARGO_TARGET_TMPDIR")).join(format!("crlf-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let f = dir.join("crlf.volt");
    std::fs::write(&f, src.replace('\n', "\r\n")).unwrap();
    let out = Command::new(common::voltc()).arg("run").arg(&f).output().unwrap();
    let _ = std::fs::remove_dir_all(&dir);
    assert_eq!(String::from_utf8_lossy(&out.stdout).trim_end(), directives(&src, "expect").join("\n"), "{}", String::from_utf8_lossy(&out.stderr));
}

/// examples/units.volt: one comptime call declares a fn for every pair of its 40 units, which
/// voltc expand lists (the example says so)
#[test]
fn units_example_expands() {
    let out = Command::new(common::voltc())
        .args(["expand", "units.volt", "--std", "../std"])
        .current_dir(Path::new(env!("CARGO_MANIFEST_DIR")).join("examples"))
        .output()
        .unwrap();
    let text = String::from_utf8_lossy(&out.stdout).to_string() + &String::from_utf8_lossy(&out.stderr);
    let fns = text.lines().filter(|l| l.contains(": attach fn ") && l.contains("_to_")).count();
    assert_eq!(fns, 40 * 39, "fns units.volt's one call declared: {text}");
}
