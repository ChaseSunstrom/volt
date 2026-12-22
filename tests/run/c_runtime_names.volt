// a header's macros named as something in Volt's own C (its runtime's, its prelude's, what it makes of
// this program): each is the header's, and that C has its own. tests/run/c_runtime_names_c.volt runs
// it through the C backend, whose C is all in one file
use std::io;
use { "c_runtime_names.h" } as c;

struct node { size: i32; len: u64; ptr: node* = null; next: u8 = 0; }

enum shape { DOT, LINE: i64, BOX: node }
error state { CANCEL }

fn half(n: i32) -> state!i32 {
    if (n % 2 != 0) {
        return .CANCEL;
    }
    return n / 2;
}

fn sum(args: i32[..]) -> i32 {
    var out: i32 = 0;
    for (v) in args {
        out += v;
    }
    return out;
}

fn area(s: shape) -> i64 {
    match (s) {
        .DOT => { return 0; },
        .LINE(len) => { return len; },
        .BOX(b) => { return @cast<i64>(b.size) * @cast<i64>(b.len); },
    }
}

async fn later(n: i32) -> i32 {
    var a = n + 1;
    suspend;
    a *= 2;
    return a;
}

async fn twice(n: i32) -> i32 {
    val frame = async later(n);
    resume frame;
    return await frame;
}

fn main() -> void {
    std::println("{} {} {} {}", c::size, c::len, c::ptr, c::all_names());
    std::println("{} {}", c::magic, c::free);
    var b: node = { size: 3, len: 14 };
    b.ptr = &b;
    std::println("{} {}", b.size, area(shape::BOX(b)) + area(shape::LINE(5)) + area(shape::DOT));
    std::println("{} {}", half(8) catch -1, half(7) catch -1);
    val some: i32[] = { 1, 2, 3 };
    std::println("{}", sum(some));
    var text: std::string = {};
    for (i) in 0..5 {
        text.append("ab");
        text.append_uint(@cast<u64>(i));
    }
    std::println("{} {} {}", text, 1.0 / 3.0, @cast<f32>(0.1));
    val big: u128 = @cast<u128>(1) << 100;
    std::println("{} {}", big / 7, big % 1000);
    val add = |b| (n: i32) -> i32 { return b.size + n; };
    std::println("{} {}", add(4), twice(20));
    val m = c::mixed_one() ?? return;
    c::mixed_set_low_bits(m, 5);
    c::mixed_set_cells(m, 2, 77);
    std::println("{} {}", c::mixed_get_low_bits(m), c::mixed_get_cells(m, 2));
    val z = c::turned({ re: 2.0, im: 3.0 });
    std::println("{} {}", z.re, z.im);
    val q = c::swapped(b.size, 9);
    std::println("{} {}", q.x_, q.y_);
}
// expect: 158 99 135 18721
// expect: 106 73
// expect: 3 47
// expect: 4 -1
// expect: 6
// expect: ab0ab1ab2ab3ab4 0.3333333333333333 0.1
// expect: 181092942889747057356671886482 376
// expect: 7 42
// expect: 5 77
// expect: -3 2
// expect: 9 3
