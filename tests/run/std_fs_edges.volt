// flags: --leak-check
use std::io;
use std::text;
use std::fmt;
use std::fs;
// std::fs where files aren't plain: directories asked for as files, a file copied to itself, names in any
// characters and paths longer than Windows' 260, switching between reading and writing, odd line ends

extern "C" fn getpid() -> i32;

fn show(what: str, r: std::fs::fs_error!void) -> void {
    r catch |e| {
        std::println("{}: {}", what, e);
        return;
    };
    std::println("{}: ok", what);
}

fn text_of(path: str) -> std::string {
    return std::fs::read_file(path) catch |e| std::string::from("can't read");
}

fn main() -> !void {
    var name = std::string::from("/tmp/volt-fs-edges-");
    name.append_int(getpid());
    val root = name.as_str();
    try std::fs::create_dir_all(root);
    val file = std::path::join(root, "file.txt");
    try std::fs::write_file(file.as_str(), "precious");

    // a directory isn't a file, and one that can't be copied leaves the target alone
    std::println("{} {} {}", std::fs::size(root).err, std::fs::read_file(root).err, std::fs::read_file("/").err);
    show("open a directory", opened(root, "r"));
    show("write a directory", opened(root, "w"));
    show("copy a directory", std::fs::copy_file(root, file.as_str()));
    show("remove a directory as a file", std::fs::remove_file(root));
    show("list a file", list(file.as_str()));
    std::println("{} {}", text_of(file.as_str()).as_str(), try std::fs::size(file.as_str()));

    // the "\r" of a last line without an end is its own; only "\r\n" goes
    val ends = std::path::join(root, "ends.txt");
    try std::fs::write_file(ends.as_str(), "a\r\nb\rc\n\r\nd\r");
    {
        var f = try std::fs::open(ends.as_str());
        for (l) in f.lines() {
            std::print("{} ", l.len());
        }
        std::println("");
    }

    // reading and writing one file by turns: each goes on where the other stopped
    {
        try std::fs::write_file(ends.as_str(), "0123456789");
        var f = try std::fs::open(ends.as_str(), "r+");
        var three: u8[3];
        try f.read(three[..]);
        try f.write("abc");
        val at = try f.position();
        try f.read(three[..]);
        std::println("{} {}", at, @cast<str>(three[..]));
        try f.write("Z");
    }
    std::println("{}", text_of(ends.as_str()).as_str());

    // names in any characters
    val odd = std::path::join(root, "\u{e9}t\u{e9} \u{65e5}\u{672c}");
    val inside = std::path::join(odd.as_str(), "\u{1f600}.txt");
    try std::fs::create_dir(odd.as_str());
    try std::fs::write_file(inside.as_str(), "smile");
    val names = try std::fs::list_dir(odd.as_str());
    std::println("{} {} {}", names[0].as_str(), std::fs::is_dir(odd.as_str()), text_of(inside.as_str()).as_str());
    val home = std::process::cwd();
    try std::process::set_cwd(odd.as_str());
    std::println("{} {}", std::path::file_name(std::process::cwd().as_str()), std::fs::exists("\u{1f600}.txt"));
    try std::process::set_cwd(home.as_str());

    // a path longer than 260 characters, down and back up
    var deep = std::path::join(root, "deep");
    for (i) in 0..12 {
        deep = std::path::join(deep.as_str(), "a-directory-with-a-long-name");
    }
    try std::fs::create_dir_all(deep.as_str());
    val far = std::path::join(deep.as_str(), "far.txt");
    val moved = std::path::join(deep.as_str(), "moved.txt");
    try std::fs::write_file(far.as_str(), "deep down");
    try std::fs::rename(far.as_str(), moved.as_str());
    try std::fs::copy_file(moved.as_str(), far.as_str());
    std::println("{} {} {}", deep.len() > 300, text_of(far.as_str()).as_str(), (try std::fs::walk(root)).len);

    // too long for any system, and a NUL
    var long: std::string = {};
    for (i) in 0..300 {
        long.push('n');
    }
    show("a long name", std::fs::write_file(std::path::join(root, long.as_str()).as_str(), ""));
    show("a NUL", std::fs::write_file("a\0b", ""));

    show("remove_all", std::fs::remove_all(root));
    std::println("{}", std::fs::exists(root));
    std::println("{} {}", std::path::extension("a/.."), std::path::stem(".."));
}

fn opened(path: str, mode: str) -> std::fs::fs_error!void {
    try std::fs::open(path, mode);
}

fn list(path: str) -> std::fs::fs_error!void {
    try std::fs::list_dir(path);
}
// expect: IS_A_DIR IS_A_DIR IS_A_DIR
// expect: open a directory: IS_A_DIR
// expect: write a directory: IS_A_DIR
// expect: copy a directory: IS_A_DIR
// expect: remove a directory as a file: IS_A_DIR
// expect: list a file: NOT_A_DIR
// expect: precious 8
// expect: 1 3 0 2 
// expect: 6 678
// expect: 012abc678Z
// expect: 😀.txt true smile
// expect: été 日本 true
// expect: true deep down 5
// expect: a long name: BAD_PATH
// expect: a NUL: BAD_PATH
// expect: remove_all: ok
// expect: false
// expect: null ..
