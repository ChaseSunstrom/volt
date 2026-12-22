use std::io;
use std::thread;
// a thread has as much stack as main usually does, on every system (macOS gives one 512 KB if not asked
// for more, musl 128 KB): this goes 4 MB deep

fn deep(n: i32) -> i32 {
    var block: u8[65536];
    block[@cast<usize>(n)] = 1;
    if (n == 0) {
        return 0;
    }
    return deep(n - 1) + @cast<i32>(block[@cast<usize>(n)]);
}

fn main() -> !void {
    var t = try std::thread::spawn(|| () {
        std::println("{} blocks deep", deep(62));
    });
}
// expect: 62 blocks deep
