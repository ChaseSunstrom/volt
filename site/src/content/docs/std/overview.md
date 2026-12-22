---
title: The standard library
description: What std is, what's in it, and how to bring your own.
sidebar:
  order: 1
---

`std` is an ordinary package: a directory of `.volt` files that voltc compiles along with your
program (`--std DIR`, `$VOLT_STD`, or the `std/` next to voltc). The compiler knows only a few of
its names (`@derive` falls back to `std::derive`'s traits; bindings and C++ imports use `std::vec`
and `std::string`), so a std of your own can replace it as long as it keeps those.

Each file is wrapped in `namespace std`, and most declare a namespace of their own inside it. The
parts that need an OS (files, processes, time, random bytes, networking and threads) have code for
Linux, macOS, FreeBSD and Windows, 64-bit, on x86-64 and ARM64 (and for [32-bit
Linux](/volt/voltc/backends/#32-bit-programs)), picked with
[`@cfg`](/volt/guide/comptime/#the-target). The tests run on all of them but FreeBSD, whose code
they only compile:

| Module | What it has |
| --- | --- |
| [`std::io`](/volt/std/io/) | `println`, `print`, `eprintln`, `eprint`: formatted output, checked at compile time ([Printing](/volt/guide/printing/#printing)) |
| [`std::fmt`](/volt/std/fmt/) | `format` (text as a `std::string`) and `write` (into any writer); format specifiers like `{:>8.2}` ([Formatting into strings and writers](/volt/guide/printing/#formatting-into-strings-and-writers)) |
| [`std::text`](/volt/std/text/) | methods on `str`: search, trim, split, replace, case, parse numbers; UTF-8; ASCII classes on `u8`; `join` ([Text and strings](/volt/std/strings/)) |
| [`std::string`](/volt/std/string/) | `string`: owned, growable UTF-8 text ([Building text](/volt/std/strings/#building-text)) |
| [`std::vec`](/volt/std/vec/) | `vec<T>`: a growable array that owns its elements; `insert`, `remove`, `retain`, `dedup` |
| [`std::map`](/volt/std/map/) | `map<K, V>`: a hash map, `iter()` over its entries, and `hash` for the built-in key types |
| [`std::set`](/volt/std/set/) | `set<T>`: a hash set |
| [`std::sorted_map`](/volt/std/sorted_map/) | `sorted_map<K, V>`: a map that walks its keys in order |
| [`std::deque`](/volt/std/deque/) | `deque<T>`: a double-ended queue |
| [`std::heap`](/volt/std/heap/) | `heap<T>`: a priority queue, smallest first |
| [`std::slice`](/volt/std/slice/) | on any `T[..]`: stable `sort`, `sort_by`, `binary_search`, `reverse`, `contains`, `min`, `max` ([Collections and algorithms](/volt/std/collections/#slices-sorting-and-searching)) |
| [`std::compare`](/volt/std/compare/) | `eq` and `cmp`, which collections and algorithms compare values with ([Comparing values](/volt/std/collections/#comparing-values-eq-cmp-and-hash)) |
| [`std::derive`](/volt/std/derive/) | what `@derive(eq, hash, fmt, json)` attaches ([Derive](/volt/guide/comptime/#derive)) |
| [`std::math`](/volt/std/math/) | constants, `sqrt`, `pow`, trig and the rest of libm (f64 and f32; in Volt as `std::math::portable`), `min`/`max`/`clamp`, integer limits, checked and saturating arithmetic, `gcd`/`lcm` ([Math](/volt/std/math-functions/)) |
| [`std::simd`](/volt/std/simd/) | SIMD vectors (`f64x2`, `f32x4`, `i32x4`, ..., or `vec(T, n)`): arithmetic and shifts lane by lane, `==` over every lane, lanes by index, `splat`, `sum`, `load`, `store`, `lanes_eq`, printing ([SIMD vectors](/volt/std/math-functions/#simd-vectors)) |
| [`std::random`](/volt/std/random/) | random numbers (xoshiro256**), seeded or from the OS; ranges, floats, shuffle, choose; secure OS bytes ([Random numbers](/volt/std/math-functions/#random-numbers)) |
| [`std::mem`](/volt/std/mem/) | the allocator trait and allocators (`arena`, `fixed_buffer`, `failing`), `box<T>` (an owning pointer), `T::new`, `mem_error` ([Allocators](/volt/std/allocators/)) |
| [`std::fs`](/volt/std/fs/) | files and directories: whole files, file streams (`open`, `read_line`, `seek`), listing, walking, creating, removing ([Files](/volt/std/files/)) |
| [`std::path`](/volt/std/path/) | paths as text: `join`, `parent`, `file_name`, `extension`, `normalize` ([Paths](/volt/std/files/#paths)) |
| [`std::process`](/volt/std/process/) | running programs, arguments, the environment and the working directory, `exit` ([Processes](/volt/std/processes/)) |
| [`std::time`](/volt/std/time/) | the monotonic clock, the wall clock, `sleep`, durations, UTC dates in ISO 8601 ([Time](/volt/std/files/#time)) |
| [`std::net`](/volt/std/net/) | TCP (`listen`, `connect`, streams), UDP, `resolve`, timeouts; the same on Linux, macOS, FreeBSD and Windows ([Networking](/volt/std/networking/)) |
| [`std::thread`](/volt/std/thread/) | threads (`spawn`, `join`), `mutex<T>` and its guard, `cond`, `atomic_i64`/`atomic_bool`, `shared<T>`, `channel<T>` ([Threads](/volt/std/threads/)) |
| [`std::json`](/volt/std/json/) | JSON values: parse, build and print ([JSON](/volt/std/json-data/)) |
| [`std::html`](/volt/std/html/) | text escaped for HTML, and templates (slots, loops, conditions) rendered from JSON values or checked against a type while compiling ([HTML templates](/volt/std/json-data/#html-templates)) |
| [`std::base64`, `std::hex`](/volt/std/encoding/) | bytes as base64 (standard and URL-safe) or hex text, and back ([Encoding and hashing](/volt/std/encoding-hashing/)) |
| [`std::digest`](/volt/std/digest/) | CRC-32, 64-bit FNV-1a and SHA-256 (in one call, or fed in pieces) ([Checksums and hashes](/volt/std/encoding-hashing/#checksums-and-hashes)) |
| [`std::softfloat`](/volt/std/softfloat/) | IEEE 754 arithmetic, comparison and conversion on the bits of `f32`s, `f64`s and `f128`s with integer instructions only: what [bare metal](/volt/voltc/bare-metal/) cores without a floating-point unit use, and `f128` where [the C runtime has none](/volt/guide/basics/#f128) |
| [`std::softint`](/volt/std/softint/) | division, 64-bit shifts and wide multiplies from 32-bit operations, for cores without them (a Cortex-M0); [`std/bare.volt`](/volt/std/bare/) hands them and the rest of a bare-metal program's runtime to the compiler, in place of C's |
| [`std::func`](/volt/std/func/) | `func<F>`: a closure that owns what it captured, to return or keep ([Keeping a closure](/volt/guide/closures/#keeping-a-closure)) |
| [`std::exec`](/volt/std/exec/) | `run_all`: several async frames run together on one thread ([Running frames together](/volt/guide/async/#running-frames-together)) |
| [`std::testing`](/volt/std/testing/) | assertions that print the values they compared (`assert_eq`, `assert_near`, ...), and `run` for a file of tests ([Tests](/volt/bolt/testing/)) |

## Reaching the names

`use std::io;` makes `std::io`'s members reachable through the first namespace, so
`std::io::println` can be written `std::println`. The containers are declared directly in `std`
(`std::string`, `std::vec<T>`, `std::map<K, V>`; see [Collections](/volt/std/collections/)),
and `box` in `std::mem`.

```volt
use std::io;

fn main() -> !void {
    var names: std::vec<std::string> = {};
    try names.push(std::string::from("volt"));
    var ages: std::map<str, i32> = {};
    ages.put("volt", 1);
    val b: std::mem::box<i32> = try i32::new(5);
    std::println("{} {} {} {}", names.len, names[0], *(ages.get("volt") ?? return), b);
}
// expect: 1 volt 1 5
```

## Your own std

A std binds what only the compiler can do through two attributes:

- `@attributes([@intrinsic("println")])` on a body-less `fn` makes it a compiler builtin (the
  formatted print functions, `format` and `write`) or, for a name starting with `volt_`, a function of
  the C runtime. The runtime's functions include allocation, atomics, and threads with a wait and wake
  on a word, so another std can build threads too.
- `@attributes([@owns("ptr")])` on a struct makes it an owning pointer like `box`: it's used like a
  `T&`, and when it goes out of scope the value it points at is deleted first.

`tests/std_alt` in the repository is a std written from scratch. In bolt, `[std] path = "../mystd"`
picks one per package; `voltc --std DIR` does it by hand.

## Documentation from source

The reference pages (`std::io` and the rest) come from `voltc doc std`, which prints a package's
declarations and their comments as JSON (the comment block directly above a declaration, or after a
field on its line). Run it on your own packages with `voltc doc NAME --pkg NAME=DIR`.
