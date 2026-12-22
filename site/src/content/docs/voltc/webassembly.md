---
title: WebAssembly
description: Building Volt into WebAssembly modules for web pages and WASI hosts, with no C compiler and no C library.
sidebar:
  order: 6
---

`--target wasm32-none` and `--target wasm32-wasi` build a program into a WebAssembly module. As on
[bare metal](/volt/voltc/bare-metal/), nothing in the build is C: voltc compiles the
program and std through LLVM and links the module with `wasm-ld`, which comes with LLVM's lld and
has to be on the PATH. `voltc run` doesn't run a module; a host does ([below](#running-a-module)).

```sh
voltc build hello.volt --target wasm32-wasi -o hello.wasm   # for a WASI host
voltc build hello.volt --target wasm32-none -o hello.wasm   # for a web page
```

## The two targets

| `--target` | For | Imports |
| --- | --- | --- |
| `wasm32-wasi` | a WASI host: node, wasmtime, wasmer | `wasi_snapshot_preview1`'s `fd_write` and `proc_exit` |
| `wasm32-none` | a web page, or any host that gives the module a console | `env.volt_console_write(ptr, len)` and `env.volt_exit(code)` |

Both export `_start`, which runs the program's `main` and then exits with its result, the module's
`memory`, and each `export fn` under its name, for the host to call. `usize` is 32 bits, as a
pointer is. std's runtime is the bare-metal one: printing goes to the console, a panic prints its
message there and exits with 101, and the heap starts where `wasm-ld` puts `__heap_base` and grows
the memory a 64 KiB page at a time when it needs more. The stack is 1 MB. A program that defines
`volt_console_write` or `volt_exit` itself (as an `export fn`) is given that instead of the host's.

In both, `@cfg("os")` is `none` (std has no OS layer there yet), `@cfg("arch")` is `wasm32` and
`@cfg("target")` is the `--target` name, so a library can tell them apart.

## Running a module

Under node, a WASI module runs through `node:wasi` (which prints an `ExperimentalWarning`):

```js
import { readFile } from "node:fs/promises";
import { WASI } from "node:wasi";

const wasi = new WASI({ version: "preview1", args: [], env: {}, returnOnExit: true });
const { instance } = await WebAssembly.instantiate(await readFile("hello.wasm"), {
    wasi_snapshot_preview1: wasi.wasiImport,
});
process.exitCode = wasi.start(instance);
```

A page gives a `wasm32-none` module its console and exit. One `println` may write its line in
several pieces, so the console keeps them until the line ends; and the program ends by calling
`volt_exit`, which mustn't return, so it throws:

```js
class Exit {
    constructor(code) { this.code = code; }
}
let memory;
let line = "";
const text = new TextDecoder();
const env = {
    volt_console_write: (p, n) => {
        const lines = (line + text.decode(new Uint8Array(memory.buffer, p, n), { stream: true })).split("\n");
        line = lines.pop();
        lines.forEach((l) => console.log(l));
    },
    volt_exit: (code) => { throw new Exit(code); },
};
const { instance } = await WebAssembly.instantiateStreaming(fetch("hello.wasm"), { env });
memory = instance.exports.memory;
try {
    instance.exports._start();
} catch (e) {
    if (!(e instanceof Exit)) throw e;
    if (e.code !== 0) console.error(`exited with ${e.code}`);
}
```

`examples/wasm/run.mjs` runs either kind under node. The test suite builds `examples/wasm/hello.volt`,
128-bit integer arithmetic and every `f128` operation (`std::softfloat`'s quad routines: the module
has no compiler-rt) for both targets, in debug and release builds, and runs them there.

## Not yet

A program that needs one of these fails to link, with `wasm-ld: error: ... undefined symbol:` and
the name of what's missing:

- WASI's files, arguments, environment and clock: std's `fs`, `process` and `time` need an
  operating system, as on bare metal (`std::process::arg_count()` wants `volt_rt_argc`,
  `std::time::now()` `clock_gettime`).
- Threads.
- Calling JavaScript functions of your own from Volt: an `extern "C"` fn nothing in the program
  defines isn't made an import.

Nor can JavaScript call Volt: the module exports `_start` and `memory` only, not the program's
`export fn`s.
