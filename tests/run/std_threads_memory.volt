// flags: --release
use std::io;
use std::set;
use std::thread;
// what one thread allocates and another frees is used again, and so is what a thread that ended had:
// a program that runs for days needs no more memory than it has in use at once. (Each address is
// counted by the 64 KB it's in: a handful of those, not a new one all the time)

// blocks of every small size, and which 64 KBs they're in
fn blocks(seen: std::set<usize>&) -> std::mem::mem_error!std::vec<std::vec<u8>> {
    var all: std::vec<std::vec<u8>> = {};
    for (i) in 0..2000 {
        var b: std::vec<u8> = {};
        try b.reserve(@cast<usize>(8 + i % 240));
        seen.add(@cast<usize>(b.items().ptr) >> 16);
        try all.push(move b);
    }
    return all;
}

fn main() -> !void {
    // this thread allocates, the other frees
    {
        val work = try std::thread::channel<std::vec<std::vec<u8>>>::new();
        val done = try std::thread::channel<usize>::new();
        var seen: std::set<usize> = {};
        var got: usize = 0;
        val t = try std::thread::spawn(|work, done| () {
            while (true) {
                var n: usize = 0;
                {
                    val v = work.recv() ?? break;
                    n = v.len;
                }
                done.send(n);
            }
        });
        for (round) in 0..500 {
            work.send(try blocks(&seen));
            got += done.recv() ?? 0;
        }
        work.close();
        std::println("{} {}", got, seen.len() < 200);
    }
    // threads one after another, each with blocks of its own
    var seen: std::set<usize> = {};
    for (i) in 0..500 {
        val t = try std::thread::spawn(|seen&| () {
            val v = blocks(&seen) catch return;
        });
    }
    std::println("{}", seen.len() < 200);
}
// expect: 1000000 true
// expect: true
