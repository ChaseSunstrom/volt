use std::io;
// std::path's Windows rules, run on Linux: built with --cfg os=windows, linked with the Windows
// functions std names but this never calls left unresolved (tests/selfhost.rs, windows_paths_run)

fn main() -> void {
    std::println("[{}] [{}] [{}] [{}] [{}]", std::path::parent("C:\\a\\b"), std::path::parent("C:\\a"), std::path::parent("C:\\"), std::path::parent("a/b\\c"), std::path::parent("\\\\server\\share\\a"));
    std::println("[{}] [{}] [{}] [{}]", std::path::file_name("C:\\a\\b.txt"), std::path::file_name("C:\\"), std::path::file_name("a\\b\\"), std::path::extension("C:\\a.b\\c") ?? "none");
    std::println("{} {} {} {} {}", std::path::is_absolute("C:\\x"), std::path::is_absolute("D:/x"), std::path::is_absolute("\\x"), std::path::is_absolute("C:x"), std::path::is_absolute("x\\y"));
    val (j1, j2, j3) = (std::path::join("C:\\d", "x"), std::path::join("C:\\d\\", "x"), std::path::join("a", "C:\\y"));
    std::println("[{}] [{}] [{}]", j1.as_str(), j2.as_str(), j3.as_str());
    val (n1, n2, n3, n4) = (std::path::normalize("C:\\a\\.\\b\\..\\c\\"), std::path::normalize("C:/../x"), std::path::normalize("\\\\server\\share\\d\\..\\y"), std::path::normalize("a/b\\..\\c"));
    std::println("[{}] [{}] [{}] [{}]", n1.as_str(), n2.as_str(), n3.as_str(), n4.as_str());

    // a share is a root: nothing is above it, and it isn't a name in its server
    std::println("[{}] [{}] [{}]", std::path::parent("\\\\server\\share"), std::path::parent("\\\\server\\share\\"), std::path::file_name("//server/share"));
    val (s1, s2, s3) = (std::path::normalize("\\\\server\\share\\..\\..\\y"), std::path::join("\\\\server\\share", "x"), std::path::join("\\\\server\\share\\d", "\\x"));
    std::println("[{}] [{}] [{}]", s1.as_str(), s2.as_str(), s3.as_str());
    // so are the long spellings of a drive and a share
    val (v1, v2) = (std::path::normalize("\\\\?\\C:\\a\\..\\..\\b"), std::path::normalize("\\\\?\\UNC\\server\\share\\..\\b"));
    std::println("[{}] [{}] [{}]", v1.as_str(), v2.as_str(), std::path::parent("\\\\?\\C:\\a"));
    // "C:x" is relative to where drive C is, and "\\x" at the root of the drive it's joined to
    val (d1, d2, d3, d4) = (std::path::join("C:", "x"), std::path::join("C:\\d", "\\x"), std::path::join("C:\\d", "D:x"), std::path::normalize("C:a\\..\\..\\b"));
    std::println("[{}] [{}] [{}] [{}] [{}] [{}]", d1.as_str(), d2.as_str(), d3.as_str(), d4.as_str(), std::path::parent("C:x"), std::path::file_name("C:x"));
}
// expect: [C:\a] [C:\] [C:\] [a/b] [\\server\share\]
// expect: [b.txt] [] [b] [none]
// expect: true true true false false
// expect: [C:\d\x] [C:\d\x] [C:\y]
// expect: [C:\a\c] [C:/x] [\\server\share\y] [a\c]
// expect: [\\server\share] [\\server\share\] []
// expect: [\\server\share\y] [\\server\share\x] [\\server\share\x]
// expect: [\\?\C:\b] [\\?\UNC\server\share\b] [\\?\C:\]
// expect: [C:x] [C:\x] [D:x] [C:..\b] [C:] [x]
