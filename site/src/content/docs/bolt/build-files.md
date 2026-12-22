---
title: Build files
description: Build logic written in Volt, with the bolt package's API.
sidebar:
  order: 6
---

A build file is an ordinary Volt program that bolt builds and runs before it builds the package, and
that tells bolt what else the build needs: C code to compile along, a library to link, generated
Volt, a named step of its own. A package that is only Volt needs none.

It's listed in `[build] files`, and it talks to bolt through the `bolt` package:

```toml
[build]
files = ["build.volt"]
```

## Wrapping a C library

The commonest one brings a C library to whoever uses the package. With the library's sources in the
package, the build file names its `.c` files, and the Volt imports its header by path:

```volt bolt
// build.volt
fn main() -> void {
    bolt::c_source("vendor/crc.c");     // compiled into every program that uses the package
}
```

```volt ignore
// lib/crc.volt
use { "../vendor/crc.h" } as c;

public fn sum(s: str) -> u32 {
    return c::crc_sum(s.ptr, s.len);
}
```

A library that's installed on the system is linked by name instead, with `bolt::link_c("z")` (as
`-lz`), and one whose headers are found on the include path needs that directory:

```volt bolt
fn main() -> void {
    val inc = std::fmt::format("-I{}/vendor/include", std::process::cwd());
    bolt::cc_arg(inc.as_str());
}
```

(`cc_arg`'s text goes to the C compiler as it is, and bolt runs that from wherever you started it, so
a directory in a `-I` or `-L` is given in full; a build file runs in its package's directory, which
is what `cwd()` gives.) A library with a tool that knows its flags, such as `pkg-config`, is asked with
`std::process::capture`: [interop/lua](https://github.com/ChaseSunstrom/volt/blob/main/interop/lua/build.volt)
does.

What a dependency's build file adds counts too, like a Cargo build script's link lines: its
`c_source`, `link_c` and `cc_arg` go into every program built on it, and its `-I`, `-D` and `-U` into
the compiles of its library and of every library that depends on it. So nobody using the package has
to know there's C in it. The rest of what it says (its steps, its executables, `bolt::source`) is for
building that package itself, and is ignored in a dependency.

## Generating Volt

`bolt::source` adds a file to the package's programs, and the build file may have just written it:

```volt bolt
fn main() -> void {
    val text = std::fmt::format("val VERSION: str = \"{}\";\n", bolt::option("version", "dev"));
    val old = std::fs::read_file("target/version.volt") catch std::string::from("");
    if (old != text) {                              // a file written again is a program built again
        std::fs::write_file("target/version.volt", text.as_str()) catch |e| {
            @panic("can't write target/version.volt");
        };
    }
    bolt::source("target/version.volt");
}
```

`bolt build -Dversion=1.2` builds with that; `bolt::option` gives its fallback when there's no
`-Dversion=...` on the command line.

## Steps

A step is a command of the package's own, run with `bolt build NAME`: uploading, packing assets,
running a generator. `bolt::exe` builds the tool it needs from this package's sources:

```volt bolt
fn main() -> void {
    val mode = bolt::option("mode", "fast");       // bolt build assets -Dmode=small
    if (bolt::feature("turbo")) {                  // is this package's feature on?
        bolt::c_source("native/fast_math.c");
    }
    bolt::exe("gen", "tools/gen.volt");            // one more executable
    bolt::step("assets");                          // bolt build assets
    bolt::run("assets", "gen", "--mode", mode);
    bolt::cmd("assets", "echo", "assets done");
}
```

Steps run in the package's directory, their actions in the order they were added, each after the
steps it `depends` on; the first that fails stops the build. One step is always there: `install`
builds every executable. `bolt build` with no step runs none of them, but does build the `exe`s.

## The API

| Function | |
| --- | --- |
| `bolt::c_source(path)` | a C file compiled into every executable |
| `bolt::link_c(name)` | link a C library (`-lNAME`) into every executable |
| `bolt::cc_arg(arg)` | one more C compiler argument for every executable (`-I`, `-L`, `-D`, a library), passed as it is |
| `bolt::source(path)` | one more `.volt` file in every executable |
| `bolt::exe(name, paths...)` | another executable, from `.volt` files and directories: `bolt build` builds it, `bolt run --bin NAME` runs it |
| `bolt::option(name, fallback) -> str` | a `-Dname=value` from the command line, or the fallback |
| `bolt::feature(name) -> bool` | whether this package's feature is on |
| `bolt::profile() -> str` | the profile being built: `dev`, `release`, `test`, `bench` or a custom one |
| `bolt::step(name)` | a named step: `bolt build NAME` runs it |
| `bolt::cmd(step, program, args...)` | the step runs a program |
| `bolt::run(step, exe, args...)` | the step runs one of this package's executables (built first) |
| `bolt::depends(step, on)` | `step` runs after `on` (`"install"` builds every executable) |

Paths are relative to the package's directory. A step's program sees the C arguments the executables
were linked with (from `c_source`, `link_c` and `cc_arg`) in `$BOLT_CC_ARGS`, one per line, so a step
that builds more can use the same ones.

The build file is compiled with the `bolt` package and std and nothing else: it can't use the
package's own code or its dependencies. Each call prints one `@bolt` line that bolt reads after the
build file finishes; anything else a build file prints is shown as it is. The line's arguments are
separated by tabs, so an argument can't hold a tab or a line break: the build file panics.
