use std::io;
use std::text;
use std::process;
use std::thread;
// os: linux macos freebsd
// capture leaves the process's SIGPIPE as it is while it feeds a child that doesn't read (it used to
// ignore the signal for the whole process, and two at once could leave it ignored, or restore it under
// the other's write); a write to a pipe nobody reads still ends the child's input, not this program

extern "C" fn signal(sig: i32, handler: usize) -> usize;

fn main() -> !void {
    var big: std::string = {};
    for (i) in 0..200000 {
        big.push('x');
    }
    val input = big.as_str();
    {
        var ts: std::vec<std::thread::thread> = {};
        for (k) in 0..4 {
            try ts.push(try std::thread::spawn(|input| () {
                for (i) in 0..5 {
                    val some: str[3] = { "head", "-c", "1000" };
                    val r = std::process::capture(some[..], input) catch @panic("head");
                    if (r.out.len() != 1000) {
                        std::println("cut: {}", r.out.len());
                    }
                }
            }));
        }
        try ts.push(try std::thread::spawn(|input| () {
            val slow: str[3] = { "sh", "-c", "sleep 1; exec cat" };
            val r = std::process::capture(slow[..], input) catch @panic("sh");
            if (r.out.len() != 200000) {
                std::println("the slow child read {}", r.out.len());
            }
        }));
        std::time::sleep(std::time::millis(300));
        std::println("while they run: {}", signal(13, 0)); // SIGPIPE; SIG_DFL is 0
    }
    std::println("after: {}", signal(13, 0));
}
// expect: while they run: 0
// expect: after: 0
