// C++ standard headers imported by themselves whose templates once made an import that didn't
// compile: <charconv> (a deleted to_chars(bool)), <ios> (a constructor whose parameter has no Volt
// form) and <locale> (static members defined out of their class), or that have a member and a free
// function of one signature (<any>'s swap) or two classes' statics of one name (<chrono>'s is_steady)
use std::io;
use cpp { "charconv" } as chars;
use cpp { "ios" } as ios;
use cpp { "locale" } as loc;
use cpp { "any" } as any;
use cpp { "chrono" } as chrono;

fn main() -> void {
    var buf: u8[16] = {};
    val at = buf[..].ptr;
    val r = chars::stdcxx::to_chars(@cast<cstr>(at), @cast<cstr>(at + 16), 1234 as i32, 10);
    val n = @cast<usize>(r.ptr) - @cast<usize>(at);
    std::println("{} {}", n, @cast<str>(buf[0..n]));
    std::println("{}", loc::stdcxx::locale::classic().name());
    std::println("{}", ios::stdcxx::ios_base::sync_with_stdio(false));
    var a = any::stdcxx::any::new();
    var b = any::stdcxx::any::new();
    a.swap(&b);
    any::stdcxx::swap(&a, &b);
    std::println("{} {}", a.has_value(), chrono::stdcxx::chrono::steady_clock::is_steady());
}
