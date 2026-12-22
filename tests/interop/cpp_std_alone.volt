// C++ standard headers imported by themselves whose templates once made an import that didn't
// compile: <charconv> (a deleted to_chars(bool)), <ios> (a constructor whose parameter has no Volt
// form) and <locale> (static members defined out of their class)
use std::io;
use cpp { "charconv" } as chars;
use cpp { "ios" } as ios;
use cpp { "locale" } as loc;

fn main() -> void {
    var buf: u8[16] = {};
    val at = buf[..].ptr;
    val r = chars::stdcxx::to_chars(@cast<cstr>(at), @cast<cstr>(at + 16), 1234 as i32, 10);
    val n = @cast<usize>(r.ptr) - @cast<usize>(at);
    std::println("{} {}", n, @cast<str>(buf[0..n]));
    std::println("{}", loc::stdcxx::locale::classic().name());
    std::println("{}", ios::stdcxx::ios_base::sync_with_stdio(false));
}
