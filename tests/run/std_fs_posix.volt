use std::io;
use std::text;
use std::fs;
// os: linux macos freebsd
// std::fs with links, permissions and signals: a file copied to itself stays, a copy keeps its
// permissions, remove_all takes away a link and not what it points at (a "/" after it too), and a signal
// during a read that waits doesn't end it

extern "C" fn getpid() -> i32;
extern "C" fn symlink(to: cstr, at: cstr) -> i32;
extern "C" fn chmod(path: cstr, mode: u32) -> i32;
extern "C" fn access(path: cstr, mode: i32) -> i32;
extern "C" fn mkfifo(path: cstr, mode: u32) -> i32;
extern "C" fn signal(sig: i32, handler: extern "C" fn(i32) -> void) -> void*;
extern "C" fn siginterrupt(sig: i32, flag: i32) -> i32;
extern "C" fn ualarm(usecs: u32, interval: u32) -> u32;

fn on_alarm(sig: i32) -> void {}

fn main() -> !void {
    var name = std::string::from("/tmp/volt-fs-posix-");
    name.append_int(getpid());
    val root = name.as_str();
    try std::fs::create_dir_all(std::path::join(root, "real/sub").as_str());
    var file = std::path::join(root, "real/file");
    var link = std::path::join(root, "link");
    var copied = std::path::join(root, "copy");
    var pipe = std::path::join(root, "pipe");
    try std::fs::write_file(file.as_str(), "precious");

    symlink("real/file", link.c_str());
    try std::fs::copy_file(file.as_str(), link.as_str());
    std::println("[{}]", (try std::fs::read_file(file.as_str())).as_str());
    try std::fs::remove_file(link.as_str());

    try std::fs::copy_file(file.as_str(), copied.as_str());
    val plain = access(copied.c_str(), 1) == 0; // X_OK
    chmod(file.c_str(), 0o755);
    try std::fs::copy_file(file.as_str(), copied.as_str());
    std::println("{} {}", plain, access(copied.c_str(), 1) == 0);

    symlink("real", link.c_str());
    val within = try std::fs::walk(root);
    std::println("{} {}", within.len, std::fs::is_dir(link.as_str()));
    try std::fs::remove_all(std::path::join(root, "link/").as_str());
    std::println("{} {}", std::fs::exists(link.as_str()), std::fs::exists(file.as_str()));

    // a pipe with a name: the reader waits 100 ms for each line, and a signal comes every 20
    mkfifo(pipe.c_str(), 0o600);
    val at = pipe.as_str();
    var writer = try std::thread::spawn(|at| () {
        var w = std::fs::open(at, "w") catch @panic("open w");
        val parts: str[3] = { "one\nt", "wo\nthr", "ee" };
        for (part) in parts {
            std::time::sleep(std::time::millis(100));
            w.write(part) catch @panic("write");
            w.flush() catch @panic("flush");
        }
    });
    {
        var r = try std::fs::open(at);
        signal(14, on_alarm); // SIGALRM
        siginterrupt(14, 1);  // interrupt system calls instead of restarting them
        ualarm(20000, 20000);
        val first = try r.read_line() ?? std::string::from("nothing");
        val rest = try r.read_all();
        ualarm(0, 0);
        std::println("[{}] [{}]", first.as_str(), rest.as_str().trim());
    }
    writer.join();
    try std::fs::remove_all(root);
    std::println("{}", std::fs::exists(root));
}
// expect: [precious]
// expect: false true
// expect: 3 true
// expect: false true
// expect: [one] [two
// expect: three]
// expect: false
