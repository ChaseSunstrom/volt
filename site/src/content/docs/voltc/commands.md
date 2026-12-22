---
title: Commands and options
description: Every voltc command and flag.
sidebar:
  order: 1
---

`voltc` is the compiler. Every file named on the command line is part of one program:

```sh
voltc run hello.volt                       # build and run
voltc run main.volt util.volt -- -n 3      # two files; what follows -- goes to the program
voltc build --release main.volt -o app     # an optimized executable
voltc check main.volt                      # errors only, nothing built
```

A project of more than a few files is easier to keep with [bolt](/volt/bolt/overview/), which finds
the files and packages and calls voltc with them.

## Commands

| Command | What it does |
| --- | --- |
| `voltc run FILES... [-- ARGS]` | build and run; everything after `--` goes to the program. voltc exits with the program's code; when a signal ended it, voltc says which on stderr (`voltc: the program was ended by SIGSEGV (signal 11)`) and exits 128 + its number, as a shell does (on Windows it names a crash's status, such as `0xc0000005`, an access violation) |
| `voltc build FILES... [-o OUT]` | build an executable, named for the first file (`main.volt` gives `main`) unless `-o` says otherwise |
| `voltc check FILES...` | type check only |
| `voltc expand FILE[:LINE] [FILES...]` | what the comptime code in FILE (on LINE) became: values, `comptime if`/`match` branches, `comptime for` copies, generic instances, built types, the fns comptime fns declared and `@derive` output (see [Comptime](/volt/guide/comptime/#what-comptime-code-became-expand-and-voltc-expand)) |
| `voltc emit-c FILES... [-o DIR]` | print the generated C, or with `-o DIR` write it as separate files |
| `voltc emit-llvm FILES...` | print the LLVM IR |
| `voltc lib NAME [-o OUT]` | precompile package NAME's non-generic code into `libNAME.a`, or build a library other languages link, with `--shared` or `--static` (see [Packages](/volt/voltc/packages/)) |
| `voltc bindings NAME --lang L` | bindings for package NAME's `export fn`s in another language (see `--lang`) |
| `voltc doc NAME` | package NAME's declarations and doc comments, as JSON |
| `voltc parse FILE --sexp` | print the parse tree, in a canonical text form (`--sexp` is required) |
| `voltc lsp` | the [language server](/volt/editors/lsp/) (it accepts the `--stdio` that LSP clients add) |
| `voltc std-dir` | print where the std package is |
| `voltc --help`, `voltc --version` | the commands and options, or voltc's version, on stdout |

## Options

They go anywhere after the command, before or after the files. An option's value is the next argument,
or after an `=`: `--backend c`, `--backend=c`.

### What's built

| Flag | Effect |
| --- | --- |
| `-o PATH` | output file (or directory, for `emit-c`) |
| `--release` | optimize (`-O2`); drop the overflow and double-free checks, so integer overflow wraps; indexing, slicing, another variant's payload and `.value` stay checked, and a failed check traps (SIGILL on x86-64) instead of panicking; C compiled along gets `-fno-math-errno` (Volt never reads `errno`, so `sqrt` and friends become instructions); `@cfg("release")` is true |
| `--leak-check` | debug builds: exit with 102 if any allocation was never freed |
| `--backtrace` | a panic lists, after its own line, the calls that led to it: each function, innermost first, and where it was called from (`  in inner, called from app.volt:12:12`). Each call costs a few stores, so it's off by default; a debug build's panic says to use it. Async fns aren't listed (the calls they make are); 64 calls deep at most (32 on bare metal), deeper ones only counted |
| `--test` | build the program's test blocks (`test "name" { ... }`) instead of its `main`: they run one by one through `std::testing`, and the program's argument picks them by name (see [Tests](/volt/bolt/testing/#test-blocks)) |
| `--test-pkg NAME` | with `--test`, package `NAME`'s test blocks too (it implies `--test`; no program files needed) |
| `--profiler` | build for [`bolt hot`](/volt/bolt/commands/#finding-the-hot-spots): line information, frame pointers, and a sampler that writes `$VOLT_PROFILE_OUT` when the program exits (Linux on x86-64 and aarch64), with `OUT.voltmap` beside the program naming its functions. Through the C backend it's compiled with clang when that's installed and `$CC` isn't set: gcc leaves frame pointers out of leaf functions, which loses a leaf's caller |
| `--cc ARG` | pass ARG to the C compiler: a `.c` file, `-lNAME`, `-I`, `-D`... (repeatable, one word each: `--cc -L/opt/z/lib --cc -lz`); `-std=c11` or `-std=c++17` is the standard C or C++ imports are read and compiled under instead of the newest (Volt's own C, and `.c` files given here, under its GNU form) |
| `--cfg [PKG:]KEY[=VALUE]` | set KEY for `@cfg` in the program's files, or in package PKG's; `os`, `arch` and `pointer_bits` replace the host's in every package, for checking another platform's code ([the target](/volt/guide/comptime/#the-target)); building with another `arch` needs that arch's `--target`, or `--backend c` ([32-bit programs](/volt/voltc/backends/#32-bit-programs)) |

### Packages

[Packages](/volt/voltc/packages/) shows how these go together.

| Flag | Effect |
| --- | --- |
| `--std DIR`, `--no-std` | the std package (default: `$VOLT_STD`, then a `std/` next to voltc) |
| `--pkg NAME=DIR` | a package: DIR's `.volt` files, in `namespace NAME` |
| `--link NAME=LIB.a` | take package NAME's non-generic code from a `voltc lib` build |
| `--lib NAME` | with `check`: check package NAME alone, as a library (no `main`) |
| `--shared`, `--static` | with `lib`: a self-contained `.so` (`.dylib`, `.dll`) or `.a` for other languages (a shared library calling a C function nothing it links defines is refused, on Linux as on macOS and Windows; a plugin whose host provides some, as Node does an addon's `napi_*`, passes `--cc -Wl,-z,undefs` on Linux and `--cc -Wl,-undefined,dynamic_lookup` on macOS) |
| `--lang L` | with `bindings`: `c`, `cpp`, `rust`, `zig`, `python`, `pyi`, `csharp`, `java`, `go`, `lua`, `dart`, `swift`, `kotlin`, `ruby`, `node`, `js`, `ts` or `json` (the model itself, for a generator of your own) |

### Targets and backends

| Flag | Effect |
| --- | --- |
| `--target T` | build for another machine through LLVM, with no C compiler or C library: bare metal (`riscv32-none`, `riscv64-none`, `thumbv6m-none`, `thumbv7m-none`, `thumbv7em-none`, `aarch64-none`), linked by `ld.lld` ([Bare metal](/volt/voltc/bare-metal/)), or WebAssembly (`wasm32-none` for a page, `wasm32-wasi` for a WASI host), linked by `wasm-ld` ([WebAssembly](/volt/voltc/webassembly/)) |
| `--link-script FILE` | the linker script for a bare-metal `--target`: the board's memory and the symbols the start code reads |
| `--backend c\|llvm` | generate C, or native code through LLVM, the default on x86-64 and aarch64. A program LLVM can't lower is built through C by default, with a note saying so; with `--backend llvm` it's an error ([Backends](/volt/voltc/backends/)) |

### Messages

| Flag | Effect |
| --- | --- |
| `--message-format F` | `human` (default), `short` or `json`: see [Diagnostics](/volt/voltc/diagnostics/) |
| `--color WHEN` | `auto` (default), `always` or `never` |
| `--error-limit N` | show at most N errors, the first in source order (default 20; `0`: all) |

## Environment

| Variable | Used for |
| --- | --- |
| `VOLT_STD` | where std is, when `--std` isn't given |
| `CC` | the C compiler (default `cc`); it may be a command with words, like `ccache gcc` |
| `CXX` | the C++ compiler for the wrappers of imported C++ headers (default `c++`) |
| `SDKROOT` | macOS: the SDK whose headers C and C++ imports read (default: what `xcrun` says) |
| `VOLT_CLANG_RESOURCE_DIR` | libclang's resource directory, when `clang -print-resource-dir` can't find it |
| `NO_COLOR` | turn colour off (with `--color auto`) |
| `VOLT_CACHE` | where voltc keeps what it builds once: its compiled runtime, imported code in other languages and precompiled C++ headers (default `$XDG_CACHE_HOME/volt`, then `~/.cache/volt`; `%LOCALAPPDATA%\volt` on Windows; with none of these set, an import is refused). Deleting it is safe |
| `VOLT_TRIPLE` | with `emit-llvm`: the LLVM triple to lower for instead of the host's (`aarch64-unknown-linux-gnu`, say) |

An import of code in another language but C and C++ (`use { "geom.rs" }`, `use { "Geo.cs" }`...) goes
through bolt, which runs that language's own tools:

| Variable | Used for |
| --- | --- |
| `BOLT` | the bolt that imports them (default: the bolt next to voltc, then `bolt` on the PATH) |
| `CARGO`, `ZIG`, `GO`, `SWIFTC`, `KOTLINC_NATIVE` | the compiler for Rust, Zig, Go, Swift and Kotlin (default: `cargo`, `zig`, `go`, `swiftc`, `kotlinc-native` on the PATH) |
| `JAVA_HOME` | the JDK (default: the one whose `javac` is on the PATH) |
| `DOTNET`, `DOTNET_ROOT` | the `dotnet` command, or the directory it's in (default: `dotnet` on the PATH) |
| `PYTHON`, `PYTHON_CONFIG` | Python (default `python3`), and what says how to link it (default that python itself) |
| `NODE`, `JSC_PKG` | node, which strips TypeScript's types, and the pkg-config name of the JavaScriptCore the program links (default `node`, `javascriptcoregtk-4.1`) |

And to see what an import became:

| Variable | Used for |
| --- | --- |
| `VOLT_SHOW_CPP` | `1`: print the Volt declarations generated from C++ headers |
| `VOLT_SHOW_IMPORT` | `1`: print the Volt declarations generated from imports in other languages |
| `VOLT_SHOW_SHIMS` | `1`: print the shims `voltc lib` adds in front of a package's export fns (their C forms) |

## Exit codes

| Code | Meaning |
| --- | --- |
| `0` | success |
| `1` | compile errors, an unknown option or a bad option value |
| `2` | a command line that can't be carried out, which one line on stderr explains: no command, an unknown one, no files, or an option without its value |

A program built by voltc exits with what `main` returns, `1` when `main` returns an error, `101` on
a panic and `102` for a leak under `--leak-check`.

## voltc-bootstrap

`voltc-bootstrap` is the stage-0 compiler, written in Rust and
[only there to build voltc](/volt/internals/bootstrap/). It's frozen at what voltc's own sources use,
so newer language features need voltc. It has `run`, `build`, `check`, `emit-c` (to stdout), `lib`,
`std-dir` and `parse` (with `--dump`), and none of `--backtrace`, `--profiler`, `--shared`,
`--static`, `--lang`, `--backend`, `--target` or `--link-script`.
