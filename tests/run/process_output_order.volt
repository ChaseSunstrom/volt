use std::io;
use std::process;
// what's printed before run comes before what the program it starts prints (this one again), though stdout
// is buffered

fn main() -> !void {
    if (std::process::arg_count() > 1) {
        std::println("child");
        return;
    }
    val me = std::process::exe_path() ?? @panic("no path");
    val args: str[2] = { me.as_str(), "child" };
    std::println("before");
    try std::run(args[..]);
    std::println("between");
    try std::process::run_status(args[..]);
    std::println("after");
}
// expect: before
// expect: child
// expect: between
// expect: child
// expect: after
