use std::io;
use std::process;
// os: linux macos freebsd
// capture in a program that runs with its stdin closed: the pipes it makes don't take fd 0's number,
// where the child's own stdin goes

extern "C" fn close(fd: i32) -> i32;

fn main() -> !void {
    close(0);
    val args: str[3] = { "sh", "-c", "cat; echo err >&2" };
    val r = try std::process::capture(args[..], "through a pipe");
    std::println("[{}] {} {}", r.out, r.err.len(), r.code);
}
// expect: [through a pipe] 4 0
