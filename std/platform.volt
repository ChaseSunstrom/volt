// std::platform: what std's OS code shares: the number a constant has on this system, the C library's
// errno, and Windows' UTF-16 text. Internal: fs, time, random, process and net pick their system with
// @cfg("os").
// (Part of package std: the package loader wraps every file in `namespace std`.)

namespace platform {
    extern "C" fn __errno_location() -> i32&; // Linux
    extern "C" fn __error() -> i32&;          // macOS, FreeBSD
    extern "C" fn _errno() -> i32&;           // Windows (the CRT)

    // the number for this system: Linux, macOS, FreeBSD or Windows
    fn by_os(linux: i32, macos: i32, freebsd: i32, windows: i32) -> i32 {
        comptime if (@cfg("os", "windows")) {
            return windows;
        } else if (@cfg("os", "macos")) {
            return macos;
        } else if (@cfg("os", "freebsd")) {
            return freebsd;
        } else {
            return linux;
        }
    }

    // the C library's errno: why its last call failed
    fn errno() -> i32 {
        comptime if (@cfg("os", "windows")) {
            return *_errno();
        } else if (@cfg("os", "linux")) {
            return *__errno_location();
        } else {
            return *__error();
        }
    }

    // errno set back to 0, before a call that only says through it whether it failed
    fn clear_errno() -> void {
        comptime if (@cfg("os", "windows")) {
            *_errno() = 0;
        } else if (@cfg("os", "linux")) {
            *__errno_location() = 0;
        } else {
            *__error() = 0;
        }
    }

    // 32-bit Linux: the C libraries' stat, readdir, clock_gettime and socket timeouts there fill structs
    // of their own, each library's different, and with a clock that ends in 2038. The kernel's calls
    // (Linux 5.1 on) have one form for them all, the 64-bit systems', so std makes those itself. -1 and
    // errno when one fails
    extern "C" fn syscall(number: isize, ...) -> isize;

    // errno says a call stopped only because a signal handler ran (EINTR, 4 everywhere): try again
    fn interrupted() -> bool {
        return errno() == 4;
    }

    // ---------- Windows: text for the system's ...W calls, which take UTF-16 (the ...A ones take the
    // "ANSI" code page, which can't write most characters) ----------

    namespace win {
        extern "C" fn MultiByteToWideChar(page: u32, flags: u32, text: u8*, len: i32, out: u16*, room: i32) -> i32;
        extern "C" fn WideCharToMultiByte(page: u32, flags: u32, text: u16*, len: i32, out: u8*, room: i32, fallback: void*, used: void*) -> i32;
        extern "C" fn GetFullPathNameW(path: u16*, room: u32, out: u16*, name: void*) -> u32;
    }

    // text as UTF-16 with a NUL after it; null if it holds a NUL or isn't UTF-8
    @attributes([@cfg("os", "windows")])
    fn wide(text: str) -> std::vec<u16>? {
        for (b) in text {
            if (b == 0) {
                return null;
            }
        }
        if (text.len > 0x3fffffff) {
            return null;
        }
        var out: std::vec<u16> = {};
        // UTF-16 never has more units than UTF-8 has bytes
        out.resize(text.len + 1, 0) catch @panic("out of memory");
        if (text.len > 0) {
            // CP_UTF8, MB_ERR_INVALID_CHARS
            val n = win::MultiByteToWideChar(65001, 8, @cast<u8*>(text.ptr), @cast<i32>(text.len), out.ptr, @cast<i32>(text.len));
            if (n <= 0) {
                return null;
            }
            out.truncate(@cast<usize>(n) + 1);
        }
        return out;
    }

    // the n units at text as UTF-8 (half of a surrogate pair is U+FFFD)
    <A: std::mem::allocator>
    fn narrow(text: u16*, n: usize, allocator: A) -> std::string<A> {
        var out = std::string::new_in(move allocator);
        if (n == 0) {
            return out;
        }
        val none = @cast<void*>(0);
        val len = win::WideCharToMultiByte(65001, 0, text, @cast<i32>(n), @cast<u8*>(0), 0, none, none);
        out.bytes.resize(@cast<usize>(len), 0) catch @panic("out of memory");
        win::WideCharToMultiByte(65001, 0, text, @cast<i32>(n), out.bytes.ptr, len, none, none);
        return out;
    }

    // a path as UTF-16 with a NUL after it, as wide. The calls refuse a path past 260 characters (a
    // directory's past 248) unless it's a full one behind "\\?\", so a long one goes to them as that.
    // null if it can't be a path
    @attributes([@cfg("os", "windows")])
    fn wide_path(path: str) -> std::vec<u16>? {
        var given = wide(path) ?? return null;
        if (path.starts_with("\\\\?\\") || path.starts_with("\\\\.\\")) {
            return given;
        }
        // (counted from the working directory: a short relative path can be a long one)
        val none = @cast<void*>(0);
        val need = win::GetFullPathNameW(given.ptr, 0, @cast<u16*>(0), none);
        if (need < 248) {
            return given;
        }
        var full: std::vec<u16> = {};
        full.resize(@cast<usize>(need), 0) catch @panic("out of memory");
        val n = @cast<usize>(win::GetFullPathNameW(given.ptr, need, full.ptr, none));
        if (n == 0 || n >= full.len) {
            return given;
        }
        // a name of more than 255 characters is one no filesystem takes, and the calls don't agree on how
        // they say so
        var part: usize = 0;
        for (c) in full.items()[0..n] {
            part += 1;
            if (c == '\\') {
                part = 0;
            }
            if (part > 255) {
                return null;
            }
        }
        // \\?\C:\dir, and \\?\UNC\server\share for \\server\share
        var out: std::vec<u16> = {};
        var from: usize = 0;
        var prefix = "\\\\?\\";
        if (full[0] == '\\' && full[1] == '\\') {
            prefix = "\\\\?\\UNC";
            from = 1;
        }
        for (b) in prefix {
            out.push(@cast<u16>(b)) catch @panic("out of memory");
        }
        out.extend(full.items()[from..n]) catch @panic("out of memory");
        out.push(0) catch @panic("out of memory");
        return out;
    }

    // how many units text has before its NUL
    @attributes([@cfg("os", "windows")])
    fn wide_len(text: u16*) -> usize {
        var n: usize = 0;
        while (text[n] != 0) {
            n += 1;
        }
        return n;
    }
}
