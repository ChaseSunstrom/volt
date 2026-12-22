// declarations as other languages write them: each error says how Volt does (a good item goes
// between them, where the parser picks up again)
// flags: --error-limit 0
import std.io;

fn ok1() -> void {
}

int main() {
}

fn ok2() -> void {
}

static int counter = 0;

fn ok3() -> void {
}

let limit = 10;

fn ok4() -> void {
}

func area(w: f64) {
}

fn ok5() -> void {
}

class shape {
}

fn ok6() -> void {
}

impl shape {
}

fn ok7() -> void {
}

fn max<T: type>(a: T, b: T) -> T {
    return a;
}

fn ok8() -> void {
}

fn add(int a, int b) -> int {
}

fn ok9() -> void {
}

fn area(&self) -> f64 {
}

fn ok10() -> void {
}

fn half(x: i32) i32 {
    return x / 2;
}

fn ok11() -> void {
}

fn twice(x: i32): i32 {
    return x * 2;
}

fn ok12() -> void {
}

struct point {
    int x;
}

fn ok13() -> void {
}

struct named {
    fn name() -> str {
    }
}

fn ok14() -> void {
}

struct done {
    x: i32;
};

fn ok15() -> void {
}

enum color { RED; GREEN }

fn ok16() -> void {
}

std::println("hi");

fn ok17() -> void {
}

sturct typo {
}

fn ok18() -> void {
}

@derive(json)
struct tagged {
}

fn ok19() -> void {
}

struct square extends shape {
}

fn ok20() -> void {
}

enum tree {
    LEAF(i32),
    NONE,
}

fn ok21() -> void {
}

fn (r: shape) width() -> f64 {
    return r.w;
}

fn ok22() -> void {
}

attach fn +(this: shape, o: shape) -> shape {
    return this;
}

fn ok23() -> void {
}

attach shape {
    fn height(this: shape&) -> f64 {
        return 1.0;
    }
}

fn ok24() -> void {
}

fn nothing() -> {
}

fn ok25() -> void {
}

struct<T: type> list {
    x: T;
}

fn ok26() -> void {
}

type id u32;

fn ok27() -> void {
}

test adds {
}

fn ok28() -> void {
}

inline fn quick() -> void {
}

fn ok29() -> void {
}

use { "stdio.h" };

fn ok30() -> void {
}

extern "C" {
    fn puts(s: cstr) -> i32;
}

fn ok31() -> void {
}

area(w: f64) -> f64 {
    return w;
}

fn ok32() -> void {
}
