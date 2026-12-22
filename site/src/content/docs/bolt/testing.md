---
title: Tests, examples and benchmarks
description: tests/, examples/ and benches/, and how bolt runs them.
sidebar:
  order: 7
---

`bolt test` builds and runs two kinds of test: test blocks, which sit next to the code they test, and
the programs in `tests/`, which use the package from outside.

```sh
bolt test              # all of them
bolt test clamp        # those with "clamp" in their name
bolt test --no-run     # build them only
```

Debug checks are on in tests, so an overflow or an out-of-bounds index fails the test with a
message; a profile with `leak-check = true` fails leaking tests too.

## Test blocks

`test "name" { ... }` is a test, in any source file:

```volt
use std::io;
use std::testing;

fn clamp(x: i32, lo: i32, hi: i32) -> i32 {
    if (x < lo) { return lo; }
    if (x > hi) { return hi; }
    return x;
}

fn main() -> void {
    std::println("{}", clamp(15, 0, 10));
}

test "clamp keeps values in range" {
    try std::testing::assert_eq(clamp(15, 0, 10), 10);
    try std::testing::assert_eq(clamp(-3, 0, 10), 0);
}

test "clamp leaves the rest" {
    try std::testing::assert_eq(clamp(4, 0, 10), 4);
}
// expect: 10
```

`bolt test` runs them, or `voltc run --test main.volt` without bolt:

```txt
test clamp keeps values in range ... ok
test clamp leaves the rest ... ok
2 passed, 0 failed
```

A block's body is like a function's that returns `!void`, so the [assertions](#assertions) work with
`try`, and it can reach everything in its package, exported or not. An ordinary build leaves test
blocks out. A test block takes no attributes: a test for one platform checks it inside,
`comptime if (@cfg("os", "linux")) { ... }`.

bolt builds each bin's sources with their test blocks (`voltc --test`), and the library's from source
(`--test-pkg`). It looks for a line that starts `test "`, so a block starts its line. A dependency's
test blocks don't run.

## Programs in tests/

Each `.volt` file (or subdirectory) in `tests/` is a program, built with the test profile and run in
the package's directory. It passes when it exits with 0. It uses the package's library like any other
code (`app::name`), and can use `[dev-dependencies]`.

The simplest is a plain `main() -> !void` that calls the assertions with `try`: the first one that
fails ends it with exit code 1. For several tests in one program, `std::testing::run` takes a list of
named functions. It runs every one, even after one fails, and prints `test NAME ... ok` or
`... FAILED` for each, then a count. A test that fails with some other error shows its name, as in
`FAILED (NOT_FOUND)`. `run` returns the exit code:

```volt
use std::io;
use std::testing;

fn add(a: i32, b: i32) -> i32 { return a + b; }

fn adds() -> !void {
    try std::testing::assert_eq(add(2, 2), 4);
    try std::testing::assert_eq(add(-1, 1), 0, "opposites");
}

fn averages() -> !void {
    try std::testing::assert_near((0.1 + 0.2) / 2.0, 0.15, 1e-12);
}

fn main() -> i32 {
    val tests: std::testing::test[] = {
        { name: "adds", body: adds },
        { name: "averages", body: averages },
    };
    return std::testing::run(tests[..]);
}
// expect: test adds ... ok
// expect: test averages ... ok
// expect: 2 passed, 0 failed
```

## Assertions

`std::testing` has assertions that say what went wrong. One that fails prints to stderr where it
was called (`tests/math.volt:12:5: assertion failed: opposites`), why, and the values it compared,
and returns `FAILED`, so `try` ends the test there (the place is a last `at` argument that defaults
to [`@location()`](/volt/guide/builtins/), the call's):
- `assert(ok, what)`.
- `assert_eq(left, right, what)` and `assert_ne(left, right, what)`. These compare with `eq`, so a
  type's own `eq` is used. They take their values by value, so an owned value such as a
  `std::string` moves in: pass `copy s`, or compare `s.as_str()`.
- `assert_near(left, right, tolerance, what)`, for floats. NaN is never near anything.

`what` is optional.

## Examples

Programs in `examples/` are built by `bolt build --examples` and run with
`bolt run --example NAME`.

## Benchmarks

`bolt bench` builds the programs in `benches/` with the bench profile (optimized) and reports how
long each took. `bolt bench FILTER` picks some.
