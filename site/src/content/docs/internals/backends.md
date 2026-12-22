---
title: How the backends work
description: cgen and lgen, and what keeps their output compatible.
sidebar:
  order: 3
---

## cgen: C

`cgen.volt` writes the IR as GNU C11. Types come first (every struct, union, tagged enum and slice
type, in dependency order), then declarations, then the functions. Names are readable: a Volt
function `geo::area` becomes `v_geo__area`, locals keep their names (renamed only when they'd clash
with a C keyword, a macro from the C library, or another name), and each function starts with a
comment naming its Volt declaration.

Checked arithmetic becomes calls to the prelude's `volt_add_i32` and friends, which use the C
compiler's overflow builtins; release builds use plain wrapping arithmetic.

`emit-c -o DIR` splits the output into `prelude.h`, `runtime.c`, `volt.h`, one `.c` per source file
and `glue.c`, with a `program.c` that includes them. The C headers a program imports are in
`volt.h`, after the runtime, so none of their macros reaches it. Each name of one that the program's
own C uses too is put back to what it was once the headers are read (`#pragma push_macro`).

## lgen: LLVM

`lgen.volt` builds an LLVM module through the llvm-c API. Layouts are computed to match C's
exactly, and every function uses the target's C calling convention: System V on x86-64, AAPCS64
on aarch64 (with Apple's variant, where the caller extends small ints), or Windows x64. Each has its
own rules for passing and returning structs in registers or memory, and `tests/abi.rs` checks them
against clang: `VOLT_TRIPLE=aarch64-unknown-linux-gnu voltc emit-llvm` lowers for another host, and
each export fn in `tests/abi/sigs.volt` has to get the signature clang gives the same C. On aarch64,
C and Volt also call each other under `qemu-aarch64`. A small C unit is still compiled for the
runtime and for C headers' `static inline` functions, which the LLVM code reaches through pointers.

A few rules keep the LLVM output correct:

- aggregates are copied as plain memory (a tagged union's storage is an integer-and-bytes type,
  never one member's struct, or another member's bytes would be lost);
- zero-filling a large aggregate uses `memset`;
- struct layouts from C headers that Volt can only partly read come from libclang, as the C
  backend's do.

## The runtime

A hosted program is compiled with a small runtime. Part of it is C, in `runtime/`: `prelude.h`, which
every C unit of Volt's starts with, and `runtime.h`, which one unit has (threads, the allocator, argv
and `bolt hot`'s sampler). voltc carries both as text, in `voltc/src/runtime_c.volt`, which a test
keeps the same as the files.

The rest is in Volt, and more of it moves there over time. A function in std marked
`@runtime("volt_print_f64")` is std's Volt version of that runtime function: the compiler calls it
wherever it would call the C one, and both backends can inline it. The C version stays for programs
built without std (`--no-std`). On [bare metal](/volt/voltc/bare-metal/) (`--target`) there's no C at
all: `std/bare.volt` has the runtime functions the compiler's code calls (panics, bounds, printing,
the heap) and the ones LLVM calls (`memcpy`, 64-bit division on 32-bit cores), and voltc's start code
(`voltc/src/target.volt`) replaces C's `crt0`.

**Printing** is in `std/fmt.volt`. Text goes to the runtime as bytes and a length (`volt_put`), with
no `printf` format.

- Integers are written by a digit loop. Any base and width (`i128` included) is divided in 32-bit
  pieces, so 32-bit cores need no 128-bit division; padding counts UTF-8 characters.
- An `f16`, `f32` or `f64` is written by Ryu (Ulf Adams, PLDI 2018): the shortest text that reads
  back as the same value, found by exact integer arithmetic on the bits. It replaced up to 17 rounds
  of `snprintf` and `strtod` per float (the `print` benchmark measures it). Its tables are generated
  with exact big-integer arithmetic.
- A float with a precision (`{:.3}`, `{:.5e}`) is written from its exact decimal expansion, a big
  integer for the whole part and one digit per multiplication by 10 for the fraction, rounded half to
  even as `printf` does. A test checks it against `snprintf` on random values.
- An `f128` is written, either way, from a fraction of two big integers, one digit after another
  (Steele and White's algorithm, with Burger and Dybvig's scaling): Ryu's tables for its exponents
  would be far bigger than the code. It's slower, a few microseconds for an everyday value, and only
  a program that prints an `f128` has it.

**Reading floats** is in `std/text.volt`, for `parse_float` and JSON numbers, in three tries, as Go's
`strconv` does:

1. A number under 2^52 times or over a power of ten up to 10^22 is exact in `f64` arithmetic
   (Clinger).
2. Otherwise the first 19 digits times a 128-bit power of ten, whose high bits are the answer unless
   the power's error could reach the rounding bit (Eisel and Lemire).
3. Otherwise the digits as a big decimal, shifted by powers of two until 53 bits can be taken and
   rounded once.

A test compares it with `strtod`, bit for bit, on random doubles' texts and on the exact midpoints
between neighbours.

## Compatibility

Both backends produce the same symbols, layouts, error codes and calling conventions, so objects
from one link with the other: the bootstrap check builds libraries with each backend and links them
into programs built by the other.
