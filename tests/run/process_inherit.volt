use std::io;
use std::text;
use std::process;
use std::thread;
// os: linux
// (/proc says which fds a process has)
// a program started with run or capture inherits stdin, stdout and stderr and nothing else: not an open
// file, not a socket (it would keep a connection open after this program closed it), and not the pipes
// another thread's capture is using (that one would then wait for this program too)

// the fds past 2 that a child has, as text
fn child_fds() -> std::string {
    val args: str[3] = { "sh", "-c", "for n in 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22; do if [ -e /proc/$$/fd/$n ]; then echo $n; fi; done" };
    val r = std::process::capture(args[..], "") catch @panic("sh");
    return copy r.out;
}

fn main() -> !void {
    val before = child_fds();
    try std::fs::write_file("/tmp/volt-inherit-test", "x");
    var f = try std::fs::open("/tmp/volt-inherit-test");
    var server = try std::net::listen("127.0.0.1", 0);
    var c = try std::net::connect("127.0.0.1", server.local().port);
    var s = try server.accept();
    var u = try std::net::bind_udp("127.0.0.1", 0);
    var other = try std::thread::spawn(|| () {
        val slow: str[2] = { "sleep", "1" };
        val r = std::process::capture(slow[..], "input") catch @panic("sleep");
    });
    std::time::sleep(std::time::millis(200)); // (the other capture has started by now)
    std::println("{}", child_fds().as_str() == before.as_str());
    try std::fs::remove_file("/tmp/volt-inherit-test");
}
// expect: true
