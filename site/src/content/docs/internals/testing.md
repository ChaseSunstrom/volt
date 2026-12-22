---
title: Testing
description: The test suites and what each one guards.
sidebar:
  order: 5
---

`cargo test` runs everything, which takes a while (`tests/selfhost.rs` and `tests/interop.rs` most of
it): while you work, run the suite your change touches. The suites run a stage-1 voltc, which the first
of them to need it builds, once for each change to `voltc/src` or std.

```sh
cargo test --test golden              # one suite
cargo test --test selfhost wasm       # its tests with "wasm" in their name
cargo test                            # everything, before a pull request
```

Interop tests skip a language whose toolchain isn't installed, and the bare-metal ones skip without
qemu.

| Suite | What it checks |
| --- | --- |
| `tests/golden.rs` | every program in `tests/run` and `examples/` compiles, prints its `// expect:` lines and exits with its `// exit:` code; every file in `tests/fail` fails with its `// error:` texts; std's and `f128`'s special builds, and 32-bit Linux's |
| `tests/diag.rs` | diagnostic snapshots: each `.volt` file in `tests/diag` must print exactly the `.stderr` file of the same name |
| `tests/selfhost.rs` | stage1 checks its own sources; the reviewed C output in `tests/cgen`; a release voltc built by itself runs `tests/run` on both backends, bare metal under qemu and WebAssembly under node; the runtime and std compile for other systems; and [the bootstrap](/volt/internals/bootstrap/) |
| `tests/abi.rs` | the LLVM backend's calling conventions give each export fn in `tests/abi/sigs.volt` the signature clang gives the same C, for each host; on aarch64, C and Volt call each other under qemu |
| `tests/fuzz.rs` | broken variants of the test programs, and sources no one writes by hand (nested 100,000 deep, a 1 MB line), get diagnostics, never a crash or a hang; generated programs print the same through both backends, debug and release |
| `tests/embed.rs` | Volt embedded in C, Python and Rust programs through `voltc/embed`'s `libvoltvm.so` |
| `tests/bolt.rs` | bolt end to end: packages, workspaces, git dependencies, features, build files |
| `tests/interop.rs` | Volt with C, C++ (and its standard library), Rust, Zig, Python, Node, C#, Java, Go, Lua, Dart, Swift, Kotlin and Ruby, both ways, by hand and through bolt; and every example in `examples/interop` (its `run.sh` against its `expected.txt`) |
| `tests/lsp.rs` | a scripted session with `voltc lsp` |
| `tests/docs.rs` | every code block on this site compiles (and prints what it shows); the C and LLVM IR on the front page are what voltc writes; the std reference is current |
| `tests/site.rs` | the site's generator (`site/gen`, in Volt) builds every page with the theme's structure, and a link that goes nowhere fails the build |
| `tests/headers.rs` | every source file opens with a comment saying what it is |
| `tests/cc_env.rs` | `$CC` with a wrapper command or flags |
| `tests/cli.rs` | voltc's command line: what each misuse says and exits with, `--help` against the docs, files a build must not write over, odd paths |
| `tests/bench.rs` | ignored by default: Volt against C, C++, Rust and Zig on the programs in `bench/` (see [Benchmarks](/volt/internals/benchmarks/)) |

## Golden files

A program in `tests/run` or `tests/fail` says what it expects in comments:

```volt
use std::io;
// flags: --release

fn main() -> i32 {
    std::println("hi");
    return 3;
}
// expect: hi
// exit: 3
```

| Directive | |
| --- | --- |
| `// expect: TEXT` | the program's output, a line each, all of it and in order |
| `// expect-stderr: TEXT`, `// reject-stderr: TEXT` | appears, or mustn't appear, in what's printed to stderr |
| `// exit: N` | its exit code (default 0); `N\|M` takes either (a trap is SIGILL on x86-64, SIGTRAP on arm64) |
| `// flags: ...` | options for voltc |
| `// error: TEXT` | in `tests/fail`: appears in the diagnostics |
| `// os: linux macos` | only run on these systems |

A new test is a new file (it opens with a comment saying what it checks); no list names it. Where a
whole output is compared, in `tests/diag` and `tests/cgen`, running the suite with `VOLT_BLESS=1`
writes the expected files: read what changed before committing them.

`editors/vscode` has its own tests (`npm test`: the grammar, and where the extension looks for
voltc and bolt).
