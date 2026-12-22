---
title: Getting started with bolt
description: What bolt does, a package's layout, and the everyday commands.
sidebar:
  order: 1
---

bolt is Volt's build tool: Cargo's workflow, without a registry. It builds packages and their
dependencies (local paths and git repositories, pinned in a lock file), with features, profiles,
tests, benchmarks and build files written in Volt.

```sh
bolt new app          # a program; bolt new --lib util for a library
cd app
bolt run              # build and run
bolt build --release  # optimized, into target/release/
bolt test             # build and run every program in tests/
```

## A package

A package is a directory with a `bolt.toml`:

```toml
[package]
name = "app"
version = "0.1.0"
```

and its sources, found by convention:

```
app/
├── bolt.toml
├── src/          the program: every .volt file here is one executable, `app`
├── lib/          the library: other packages call it as app::name
├── examples/     one program per .volt file or subdirectory (bolt run --example NAME)
├── tests/        one program per file or subdirectory; each must exit 0 (bolt test)
├── benches/      one program per file or subdirectory, built with the bench profile (bolt bench)
└── target/       build output: target/debug/, target/release/, ...
```

A package can have a program, a library, or both. Its library is in `namespace NAME`, the package's
name, for everyone including its own program.

## What a build does

bolt reads the manifest (and the workspace's, if it's in one), resolves dependencies and
`bolt.lock`, turns on features, then calls voltc: every library (std, each dependency, the
package's own `lib/`) is compiled once per profile into `target/<profile>/deps/libNAME.a`, in
parallel when they don't depend on each other, and rebuilt only when its sources, its settings or
voltc change. Executables are cached the same way.

bolt runs `$VOLTC` when set, otherwise a `voltc` next to itself or on `PATH`, then a
`voltc-bootstrap` next to itself.

## Other languages

Code in another language needs nothing in `bolt.toml`: it's imported by its file, as a C header is
(`use { "../geom" } as geom;` for a Rust crate, `use { "Geo.java" } as geo;`), and bolt builds it. See
[Other languages](/volt/interop/other-languages/). A Rust, Zig or Go library with a C API of its own
can be named under [`[foreign]`](/volt/interop/rust-and-zig/#go-and-c-apis-you-write-yourself)
instead: bolt builds it, writes its header and links it in.

The other way, `[lib] bindings = ["python", "node", ...]` writes your library's bindings for those
languages, and builds the ones that need compiling (a Node addon, Lua and Ruby modules): see
[the `[lib]` table](/volt/bolt/manifest/#lib).

## Next

- [bolt.toml reference](/volt/bolt/manifest/)
- [Commands](/volt/bolt/commands/)
- [Dependencies and features](/volt/bolt/dependencies/)
- [Workspaces and profiles](/volt/bolt/workspaces/)
- [Build files](/volt/bolt/build-files/)
- [Tests, examples and benchmarks](/volt/bolt/testing/)
