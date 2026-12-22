// std::fs: files and directories: whole files, file streams, listing, walking, creating and removing.
// (Part of package std: the package loader wraps every file in `namespace std`.)

namespace fs {
    // why a file operation failed
    public error fs_error {
        NOT_FOUND,  // no such file or directory
        IO,         // reading or writing failed
        PERMISSION, // not allowed
        EXISTS,     // something is there already
        NOT_EMPTY,  // the directory still has entries
        NOT_A_DIR,  // a directory was needed
        IS_A_DIR,   // a file was needed
        BAD_PATH,   // too long for the system, a NUL byte in it, or (Windows) characters no name can have
    }

    // text with a NUL after it, in buf, for C: no allocation (a path the system takes is under 4096
    // bytes and has no NUL in it)
    fn c_text(text: str, buf: u8[..]) -> fs_error!cstr {
        if (text.len >= buf.len) {
            return fs_error::BAD_PATH;
        }
        for (b, i) in text {
            if (b == 0) {
                return fs_error::BAD_PATH;
            }
            buf[i] = b;
        }
        buf[text.len] = 0;
        return @cast<cstr>(buf.ptr);
    }

    // libc through extern "C": voltc declares these under its own names, so they never clash
    // with a program's C headers
    extern "C" fn fopen(path: cstr, mode: cstr) -> void*;
    extern "C" fn fread(buf: void*, size: usize, n: usize, f: void*) -> usize;
    extern "C" fn fwrite(buf: void*, size: usize, n: usize, f: void*) -> usize;
    extern "C" fn fclose(f: void*) -> i32;
    extern "C" fn ferror(f: void*) -> i32;
    extern "C" fn clearerr(f: void*) -> void;
    extern "C" fn fflush(f: void*) -> i32;
    extern "C" fn fseek(f: void*, offset: isize, whence: i32) -> i32; // (a C long)
    extern "C" fn ftell(f: void*) -> isize;
    extern "C" fn getline(line: u8**, cap: usize*, f: void*) -> isize;
    extern "C" fn free(p: void*) -> void;
    extern "C" fn access(path: cstr, mode: i32) -> i32;
    extern "C" fn mkdir(path: cstr, mode: u32) -> i32;
    extern "C" fn rmdir(path: cstr) -> i32;
    extern "C" fn unlink(path: cstr) -> i32;
    extern "C" fn fileno(f: void*) -> i32;
    extern "C" fn fchmod(fd: i32, mode: u32) -> i32;
    namespace sys {
        // apart from fs::rename, which a string literal would fit as well
        extern "C" fn rename(from: cstr, to: cstr) -> i32;
        extern "C" fn stat(path: cstr, out: void*) -> i32;
        extern "C" fn lstat(path: cstr, out: void*) -> i32; // a link itself, not what it points at
        extern "C" fn fstat(fd: i32, out: void*) -> i32;
    }
    extern "C" fn opendir(path: cstr) -> void*;
    extern "C" fn readdir(dir: void*) -> u8*;
    extern "C" fn closedir(dir: void*) -> i32;
    extern "C" fn dirfd(dir: void*) -> i32;
    extern "C" fn strlen(s: cstr) -> usize;

    // Windows: the CRT's names for C's FILE calls with UTF-16 paths and 64-bit offsets, and kernel32 for
    // the rest (64-bit only, where the system's calls are plain C ones). Paths go to them through
    // platform::wide_path
    namespace win {
        extern "C" fn _wfopen(path: u16*, mode: u16*) -> void*;
        extern "C" fn _fseeki64(f: void*, offset: i64, whence: i32) -> i32; // C's long is 32 bits there
        extern "C" fn _ftelli64(f: void*) -> i64;
        extern "C" fn fgetc(f: void*) -> i32;
        extern "C" fn CreateDirectoryW(path: u16*, security: void*) -> i32;
        extern "C" fn RemoveDirectoryW(path: u16*) -> i32;
        extern "C" fn DeleteFileW(path: u16*) -> i32;
        extern "C" fn CopyFileW(from: u16*, to: u16*, keep: i32) -> i32;
        extern "C" fn MoveFileExW(from: u16*, to: u16*, flags: u32) -> i32;
        extern "C" fn FindFirstFileW(pattern: u16*, data: void*) -> isize; // -1 when it fails
        extern "C" fn FindNextFileW(h: isize, data: void*) -> i32;
        extern "C" fn FindClose(h: isize) -> i32;
        extern "C" fn GetFileAttributesW(path: u16*) -> u32;
        extern "C" fn GetLastError() -> u32;
    }

    // GetFileAttributesW's answers
    fn no_attributes() -> u32 {
        return 0xffffffff;
    }
    fn dir_attribute() -> u32 {
        return 0x10;
    }
    fn link_attribute() -> u32 {
        return 0x400; // a reparse point: a symbolic link or a junction
    }

    // the attributes of what's at path, or no_attributes()
    @attributes([@cfg("os", "windows")])
    fn win_attributes(path: str) -> u32 {
        var p = platform::wide_path(path) ?? return no_attributes();
        return win::GetFileAttributesW(p.ptr);
    }

    // the fs_error for a Windows call's GetLastError
    fn from_win(e: u32) -> fs_error {
        if (e == 2 || e == 3) {
            return fs_error::NOT_FOUND; // no such file, no such path
        }
        if (e == 5 || e == 19 || e == 32 || e == 33) {
            return fs_error::PERMISSION; // access denied, a read-only disk, in use by another process
        }
        if (e == 80 || e == 183) {
            return fs_error::EXISTS;
        }
        if (e == 145) {
            return fs_error::NOT_EMPTY;
        }
        if (e == 267) {
            return fs_error::NOT_A_DIR;
        }
        if (e == 123 || e == 161 || e == 206) {
            return fs_error::BAD_PATH; // a bad name, a bad path, too long
        }
        return fs_error::IO;
    }

    // the fs_error for the last failed C library call's errno
    fn from_errno() -> fs_error {
        val e = platform::errno();
        if (e == 2) {
            return fs_error::NOT_FOUND;
        }
        if (e == 1 || e == 13 || e == 30) {
            return fs_error::PERMISSION; // EPERM, EACCES, EROFS
        }
        if (e == 17) {
            return fs_error::EXISTS;
        }
        if (e == platform::by_os(39, 66, 66, 41)) {
            return fs_error::NOT_EMPTY;
        }
        if (e == 20) {
            return fs_error::NOT_A_DIR;
        }
        if (e == 21) {
            return fs_error::IS_A_DIR;
        }
        if (e == platform::by_os(36, 63, 63, 38)) {
            return fs_error::BAD_PATH; // ENAMETOOLONG
        }
        return fs_error::IO;
    }

    // what stat says is at a path
    struct file_info {
        words: u64[32]; // the system's struct stat (224 bytes on FreeBSD, the largest)
        dir: bool;      // a directory
        plain: bool;    // a regular file
        mode: u32;      // its permissions
        size: u64;
    }

    // what's at path: where a link there leads, or the link itself with follow false (not on Windows,
    // which has win_attributes)
    fn look(path: str, follow: bool) -> fs_error!file_info {
        comptime if (@cfg("os", "windows")) {
            return fs_error::IO;
        } else {
            var pb: u8[4096];
            val p = try c_text(path, pb[..]);
            var st: file_info;
            var rc = 0;
            comptime if (@cfg("os", "linux") && @cfg("pointer_bits", "32")) {
                var flags = 0;
                if (!follow) {
                    flags = 0x100; // AT_SYMLINK_NOFOLLOW
                }
                rc = statx(-100, p, flags, &st); // AT_FDCWD
            } else {
                if (follow) {
                    rc = sys::stat(p, @cast<void*>(&st.words));
                } else {
                    rc = sys::lstat(p, @cast<void*>(&st.words));
                }
            }
            if (rc != 0) {
                return from_errno();
            }
            st.read_words();
            return st;
        }
    }

    // struct statx in st's words, by the kernel's call for 32-bit Linux
    fn statx(fd: i32, path: cstr, flags: i32, st: file_info&) -> i32 {
        comptime if (@cfg("os", "linux") && @cfg("pointer_bits", "32")) {
            var number = 291;
            comptime if (@cfg("arch", "x86")) {
                number = 383;
            } else if (@cfg("arch", "arm")) {
                number = 397;
            }
            val rc = platform::syscall(@cast<isize>(number), fd, @cast<void*>(path), flags, 0x7ff, @cast<void*>(&st.words)); // STATX_BASIC_STATS
            // the device and the inode first, where the other systems' struct stat has them
            st.words[0] = st.words[17];
            st.words[1] = st.words[4];
            return @cast<i32>(rc);
        } else {
            return -1; // (nothing calls it elsewhere, but a library of std has every fn)
        }
    }

    // the fields of a file_info, from its words
    attach fn read_words(this: file_info&) -> void {
        // where struct stat keeps st_mode and st_size: Linux on x86-64, and on the other 64-bit CPUs
        // (struct statx on 32-bit ones); macOS's (on x86-64, plain stat is the old one, with 32-bit inode numbers); FreeBSD 12's
        var mode_at: usize = 24;
        var size_at: usize = 6;
        comptime if (@cfg("os", "macos") && @cfg("arch", "x86_64")) {
            mode_at = 8;
            size_at = 9;
        } else if (@cfg("os", "macos")) {
            mode_at = 4;
            size_at = 12;
        } else if (@cfg("os", "freebsd")) {
            size_at = 14;
        } else if (@cfg("pointer_bits", "32")) {
            mode_at = 28;
            size_at = 5;
        } else if (!@cfg("arch", "x86_64")) {
            mode_at = 16;
        }
        val mode = @cast<u32>(this.words[mode_at / 8] >> @cast<u64>(mode_at % 8 * 8)) & 0xffff;
        this.dir = (mode & 0xf000) == 0x4000;
        this.plain = (mode & 0xf000) == 0x8000;
        this.mode = mode & 0o777;
        this.size = this.words[size_at];
    }

    // whether path is a directory itself, not a link to one
    fn is_own_dir(path: str) -> fs_error!bool {
        comptime if (@cfg("os", "windows")) {
            val a = win_attributes(path);
            if (a == no_attributes()) {
                return from_win(win::GetLastError());
            }
            return (a & dir_attribute()) != 0 && (a & link_attribute()) == 0;
        } else {
            val st = try look(path, false);
            return st.dir;
        }
    }

    // fopen: mode is C's, with b. No program started from here inherits the file (e, close-on-exec;
    // Windows' CRT spells it N)
    fn c_open(path: str, mode: str) -> fs_error!(void*) {
        var m: u8[8];
        var n: usize = 0;
        for (c) in mode {
            m[n] = c;
            n += 1;
        }
        comptime if (@cfg("os", "windows")) {
            m[n] = 'N';
            var p = platform::wide_path(path) ?? return fs_error::BAD_PATH;
            var wm = platform::wide(@cast<str>(m[0..n + 1])) ?? return fs_error::IO;
            val f = win::_wfopen(p.ptr, wm.ptr);
            if (f == null) {
                val e = from_errno();
                if (platform::errno() == 22) {
                    return fs_error::BAD_PATH; // EINVAL: characters a name can't have
                }
                if (e == fs_error::PERMISSION && is_dir(path)) {
                    return fs_error::IS_A_DIR;
                }
                return e;
            }
            return f;
        } else {
            m[n] = 'e';
            m[n + 1] = 0;
            var pb: u8[4096];
            val f = fopen(try c_text(path, pb[..]), @cast<cstr>(&m[0])) ?? return from_errno();
            if (mode == "rb") {
                // a directory opens for reading, and only a read says what it is (on FreeBSD before 13
                // not even that: it gives the raw entries). Windows says so here too
                var st: file_info;
                var rc = 0;
                comptime if (@cfg("os", "linux") && @cfg("pointer_bits", "32")) {
                    rc = statx(fileno(f), "", 0x1000, &st); // AT_EMPTY_PATH: fd itself
                } else {
                    rc = sys::fstat(fileno(f), @cast<void*>(&st.words));
                }
                if (rc == 0) {
                    st.read_words();
                    if (st.dir) {
                        fclose(f);
                        return fs_error::IS_A_DIR;
                    }
                }
            }
            return f;
        }
    }

    // fread into all of buf: how much, less than buf.len only at the end of the file
    fn c_read(f: void*, buf: u8[..]) -> fs_error!usize {
        var got: usize = 0;
        while (got < buf.len) {
            got += fread(@cast<void*>(buf.ptr + got), 1, buf.len - got, f);
            if (got < buf.len) {
                if (ferror(f) == 0) {
                    break;
                }
                // a signal came while it waited (reading a pipe or a terminal): go on
                if (!platform::interrupted()) {
                    return from_errno();
                }
                clearerr(f);
            }
        }
        return got;
    }

    // fseek and ftell with 64-bit offsets everywhere
    fn c_seek(f: void*, offset: i64, whence: i32) -> i32 {
        comptime if (@cfg("os", "windows")) {
            return win::_fseeki64(f, offset, whence);
        } else {
            val at = @cast<isize>(offset);
            if (@cast<i64>(at) != offset) {
                return -1; // past what a 32-bit system's C library seeks to
            }
            return fseek(f, at, whence);
        }
    }

    fn c_tell(f: void*) -> i64 {
        comptime if (@cfg("os", "windows")) {
            return win::_ftelli64(f);
        } else {
            return @cast<i64>(ftell(f));
        }
    }

    // the whole file
    <A: std::mem::allocator = std::mem::default_allocator>
    public fn read_file(path: str, allocator: A = {}) -> fs_error!std::string<A> {
        val f = try c_open(path, "rb");
        var out = std::string::new_in(move allocator);
        var buf: u8[4096];
        loop {
            val n = c_read(f, buf[..]) catch |e| {
                fclose(f);
                return e;
            };
            out.append(@cast<str>(buf[0..n]));
            if (n < buf.len) {
                break;
            }
        }
        fclose(f);
        return out;
    }

    // data written to path through fopen mode m ("wb" replaces, "ab" appends)
    fn put_file(path: str, data: str, m: str) -> fs_error!void {
        val f = try c_open(path, m);
        var written: usize = 0;
        if (data.len > 0) {
            written = fwrite(@cast<void*>(data.ptr), 1, data.len, f);
        }
        val closed = fclose(f);
        if (written != data.len || closed != 0) {
            return fs_error::IO;
        }
    }

    // replace the file's contents with data (creating it)
    public fn write_file(path: str, data: str) -> fs_error!void {
        return put_file(path, data, "wb");
    }

    // add data to the end of the file (creating it)
    public fn append_file(path: str, data: str) -> fs_error!void {
        return put_file(path, data, "ab");
    }

    // whether something is at path (a link that leads nowhere is nothing)
    public fn exists(path: str) -> bool {
        comptime if (@cfg("os", "windows")) {
            return win_attributes(path) != no_attributes();
        } else {
            var pb: u8[4096];
            val p = c_text(path, pb[..]) catch return false;
            return access(p, 0) == 0;
        }
    }

    // whether path is a directory (or a link to one)
    public fn is_dir(path: str) -> bool {
        comptime if (@cfg("os", "windows")) {
            val a = win_attributes(path);
            return a != no_attributes() && (a & dir_attribute()) != 0;
        } else {
            val st = look(path, true) catch return false;
            return st.dir;
        }
    }

    // whether path is there and isn't a directory
    public fn is_file(path: str) -> bool {
        return exists(path) && !is_dir(path);
    }

    // the size of the file at path, in bytes
    public fn size(path: str) -> fs_error!u64 {
        comptime if (@cfg("os", "windows")) {
            // (its attributes would give a link's own size)
            val f = try c_open(path, "rb");
            val ok = c_seek(f, 0, 2) == 0;
            val n = c_tell(f);
            fclose(f);
            if (!ok || n < 0) {
                return fs_error::IO;
            }
            return @cast<u64>(n);
        } else {
            val st = try look(path, true);
            if (st.dir) {
                return fs_error::IS_A_DIR;
            }
            return st.size;
        }
    }

    // the entries of directory path (not "." or ".."), in the order the system gives them: names, and
    // whether each is a directory (a link to one isn't: walking and removing don't follow links)
    <A: std::mem::allocator>
    fn scan(path: str, names: std::vec<std::string<A>, A>&, dirs: std::vec<bool, A>&) -> fs_error!void {
        comptime if (@cfg("os", "windows")) {
            return scan_windows(path, names, dirs);
        } else {
            return scan_posix(path, names, dirs);
        }
    }

    // the next entry of directory d, null after the last. On 32-bit Linux it's getdents64's, read into
    // room a few at a time: at is where in it the next one starts, end where they stop
    fn next_entry(d: void*, room: u8[..], at: usize&, end: usize&) -> u8* {
        comptime if (@cfg("os", "linux") && @cfg("pointer_bits", "32")) {
            if (*at == *end) {
                var number = 61;
                comptime if (@cfg("arch", "x86")) {
                    number = 220;
                } else if (@cfg("arch", "arm")) {
                    number = 217;
                }
                val got = platform::syscall(@cast<isize>(number), dirfd(d), @cast<void*>(room.ptr), room.len);
                if (got <= 0) {
                    return null;
                }
                *at = 0;
                *end = @cast<usize>(got);
            }
            val ent = room.ptr + *at;
            *at += @cast<usize>(room[*at + 16]) | @cast<usize>(room[*at + 17]) << 8; // d_reclen
            return ent;
        } else if (@cfg("os", "windows")) {
            return null; // (scan has Windows' own)
        } else {
            return readdir(d);
        }
    }

    // scan, through opendir and readdir
    <A: std::mem::allocator>
    fn scan_posix(path: str, names: std::vec<std::string<A>, A>&, dirs: std::vec<bool, A>&) -> fs_error!void {
        var words: u64[512];
        val room = @slice(@cast<u8*>(&words[0]), 4096); // path as C text, then next_entry's
        val d = opendir(try c_text(path, room)) ?? return from_errno();
        var at: usize = 0;
        var end: usize = 0;
        // where struct dirent keeps d_type and d_name: glibc and musl on 64-bit Linux; macOS's (on
        // x86-64, plain readdir is the old one, with 32-bit inode numbers); FreeBSD 12's
        var type_at: usize = 18;
        var name_at: usize = 19;
        comptime if (@cfg("os", "macos") && @cfg("arch", "x86_64")) {
            type_at = 6;
            name_at = 8;
        } else if (@cfg("os", "macos")) {
            type_at = 20;
            name_at = 21;
        } else if (@cfg("os", "freebsd")) {
            name_at = 24;
        }
        loop {
            platform::clear_errno(); // null is the end, or, with errno set, a failure
            val ent = next_entry(d, room, &at, &end);
            if (ent == null) {
                if (platform::errno() != 0) {
                    val e = from_errno();
                    closedir(d);
                    return e;
                }
                break;
            }
            val bytes = @slice(ent, name_at + 1);
            val cname = @cast<cstr>(&bytes[name_at]);
            val name = @cast<str>(@slice(@cast<u8*>(cname), strlen(cname)));
            if (name == "." || name == "..") {
                continue;
            }
            val kind = bytes[type_at];
            var dir = kind == 4; // DT_DIR
            if (kind == 0) {
                // DT_UNKNOWN (a filesystem without types): ask
                dir = is_own_dir(std::path::join(path, name, copy names.allocator).as_str()) catch false;
            }
            names.push(std::string::from(name, copy names.allocator)) catch @panic("out of memory");
            dirs.push(dir) catch @panic("out of memory");
        }
        closedir(d);
    }

    // scan, through FindFirstFileW and FindNextFileW
    <A: std::mem::allocator>
    fn scan_windows(path: str, names: std::vec<std::string<A>, A>&, dirs: std::vec<bool, A>&) -> fs_error!void {
        val pattern = std::path::join(path, "*", copy names.allocator);
        var p = platform::wide_path(pattern.as_str()) ?? return fs_error::BAD_PATH;
        // WIN32_FIND_DATAW: the attributes at byte 0, the name (NUL-ended) at 44
        var data: u32[148];
        val h = win::FindFirstFileW(p.ptr, @cast<void*>(&data[0]));
        if (h == -1) {
            val e = win::GetLastError();
            val a = win_attributes(path);
            if (a != no_attributes() && (a & dir_attribute()) == 0) {
                return fs_error::NOT_A_DIR;
            }
            if (e == 2 && a != no_attributes()) {
                return; // nothing in it (a drive's root has no "." or "..")
            }
            return from_win(e);
        }
        loop {
            val wname = @cast<u16*>(&data[11]);
            val name = platform::narrow(wname, platform::wide_len(wname), copy names.allocator);
            if (name.as_str() != "." && name.as_str() != "..") {
                // a link to a directory isn't one here: walking and removing don't follow links
                val a = data[0];
                names.push(move name) catch @panic("out of memory");
                dirs.push((a & dir_attribute()) != 0 && (a & link_attribute()) == 0) catch @panic("out of memory");
            }
            if (win::FindNextFileW(h, @cast<void*>(&data[0])) == 0) {
                break;
            }
        }
        val e = win::GetLastError();
        win::FindClose(h);
        if (e != 18) { // ERROR_NO_MORE_FILES
            return from_win(e);
        }
    }

    // the names in directory path (not "." or ".."), sorted
    <A: std::mem::allocator = std::mem::default_allocator>
    public fn list_dir(path: str, allocator: A = {}) -> fs_error!std::vec<std::string<A>, A> {
        var names: std::vec<std::string<A>, A> = { allocator: copy allocator };
        var dirs: std::vec<bool, A> = { allocator: copy allocator };
        try scan(path, &names, &dirs);
        names.items().sort(move allocator);
        return names;
    }

    // every file under directory path, in its subdirectories too (not the directories themselves), as
    // paths starting with path, sorted; links to directories aren't followed
    <A: std::mem::allocator = std::mem::default_allocator>
    public fn walk(path: str, allocator: A = {}) -> fs_error!std::vec<std::string<A>, A> {
        var out: std::vec<std::string<A>, A> = { allocator: copy allocator };
        try walk_into(path, &out);
        out.items().sort(move allocator);
        return out;
    }

    <A: std::mem::allocator>
    fn walk_into(dir: str, out: std::vec<std::string<A>, A>&) -> fs_error!void {
        var names: std::vec<std::string<A>, A> = { allocator: copy out.allocator };
        var dirs: std::vec<bool, A> = { allocator: copy out.allocator };
        try scan(dir, &names, &dirs);
        for (n&, i) in names.items() {
            var full = std::path::join(dir, n.as_str(), copy out.allocator);
            if (dirs[i]) {
                try walk_into(full.as_str(), out);
            } else {
                out.push(move full) catch @panic("out of memory");
            }
        }
    }

    // make directory path (its parent has to exist)
    public fn create_dir(path: str) -> fs_error!void {
        comptime if (@cfg("os", "windows")) {
            var p = platform::wide_path(path) ?? return fs_error::BAD_PATH;
            if (win::CreateDirectoryW(p.ptr, @cast<void*>(0)) == 0) {
                return from_win(win::GetLastError());
            }
        } else {
            var pb: u8[4096];
            if (mkdir(try c_text(path, pb[..]), 0o777) != 0) {
                return from_errno();
            }
        }
    }

    // make directory path and any of its parents that are missing; fine if it's there already
    public fn create_dir_all(path: str) -> fs_error!void {
        if (path.len == 0 || is_dir(path)) {
            return;
        }
        val up = std::path::parent(path);
        if (up.len > 0 && up != path) {
            try create_dir_all(up);
        }
        create_dir(path) catch |e| {
            if (e == fs_error::EXISTS && is_dir(path)) {
                return; // made meanwhile
            }
            return e;
        };
    }

    // remove the file (or link) at path
    public fn remove_file(path: str) -> fs_error!void {
        comptime if (@cfg("os", "windows")) {
            var p = platform::wide_path(path) ?? return fs_error::BAD_PATH;
            val a = win::GetFileAttributesW(p.ptr);
            if (a != no_attributes() && (a & dir_attribute()) != 0) {
                // a link to a directory is removed as a directory is
                if ((a & link_attribute()) == 0) {
                    return fs_error::IS_A_DIR;
                }
                if (win::RemoveDirectoryW(p.ptr) == 0) {
                    return from_win(win::GetLastError());
                }
            } else if (win::DeleteFileW(p.ptr) == 0) {
                return from_win(win::GetLastError());
            }
        } else {
            var pb: u8[4096];
            if (unlink(try c_text(path, pb[..])) != 0) {
                val e = from_errno();
                // macOS and FreeBSD call a directory EPERM
                if (e == fs_error::PERMISSION && (is_own_dir(path) catch false)) {
                    return fs_error::IS_A_DIR;
                }
                return e;
            }
        }
    }

    // remove directory path, which has to be empty
    public fn remove_dir(path: str) -> fs_error!void {
        comptime if (@cfg("os", "windows")) {
            var p = platform::wide_path(path) ?? return fs_error::BAD_PATH;
            if (win::RemoveDirectoryW(p.ptr) == 0) {
                return from_win(win::GetLastError());
            }
        } else {
            var pb: u8[4096];
            if (rmdir(try c_text(path, pb[..])) != 0) {
                return from_errno();
            }
        }
    }

    // remove path: a file, or a directory with everything in it. A link is removed, not followed
    public fn remove_all(path: str) -> fs_error!void {
        val p = std::path::trimmed(path); // ("link/" is what the link points at)
        if (!(try is_own_dir(p))) {
            return remove_file(p);
        }
        var names: std::vec<std::string> = {};
        var dirs: std::vec<bool> = {};
        try scan(p, &names, &dirs);
        for (n&) in names.items() {
            try remove_all(std::path::join(p, n.as_str()).as_str());
        }
        return remove_dir(p);
    }

    // move (or rename) from to to, replacing a file at to
    public fn rename(from: str, to: str) -> fs_error!void {
        comptime if (@cfg("os", "windows")) {
            var f = platform::wide_path(from) ?? return fs_error::BAD_PATH;
            var t = platform::wide_path(to) ?? return fs_error::BAD_PATH;
            // the CRT's rename won't replace a file: MOVEFILE_REPLACE_EXISTING, MOVEFILE_COPY_ALLOWED
            // (to another drive)
            if (win::MoveFileExW(f.ptr, t.ptr, 3) == 0) {
                return from_win(win::GetLastError());
            }
        } else {
            var fb: u8[4096];
            var tb: u8[4096];
            if (sys::rename(try c_text(from, fb[..]), try c_text(to, tb[..])) != 0) {
                return from_errno();
            }
        }
    }

    // copy the file at from to to (replacing it), its permissions too. A file copied to itself stays as
    // it is
    public fn copy_file(from: str, to: str) -> fs_error!void {
        comptime if (@cfg("os", "windows")) {
            var f = platform::wide_path(from) ?? return fs_error::BAD_PATH;
            var t = platform::wide_path(to) ?? return fs_error::BAD_PATH;
            if (win::CopyFileW(f.ptr, t.ptr, 0) == 0) {
                val e = win::GetLastError();
                if (is_dir(from) || is_dir(to)) {
                    return fs_error::IS_A_DIR;
                }
                return from_win(e);
            }
        } else {
            // asked before to is opened, which empties it
            val st = try look(from, true);
            if (st.dir) {
                return fs_error::IS_A_DIR;
            }
            var there: file_info;
            there = look(to, true) catch there;
            // the same device and inode: the first 16 bytes of struct stat hold them on every system
            // (and nothing else that differs within one file)
            if (there.words[0] == st.words[0] && there.words[1] == st.words[1]) {
                return;
            }
            var src = try open(from, "r");
            var dst = try open(to, "w");
            // before there's anything in it that others mustn't read (a device stays as it is; and a
            // filesystem without permissions has none to set)
            if ((try look(to, true)).plain) {
                fchmod(fileno(dst.handle), st.mode);
            }
            var buf: u8[65536];
            loop {
                val n = try src.read(buf[..]);
                if (n == 0) {
                    break;
                }
                try dst.write(@cast<str>(buf[0..n]));
            }
            try dst.flush();
        }
    }

    // where seek counts from
    public enum seek_from {
        START,   // the start of the file
        CURRENT, // the current position
        END,     // the end of the file
    }

    // An open file, read and written through a buffer (C's FILE). Closed when it's deleted. (Send and
    // sync: C's FILE locks itself.)
    @attributes([@send, @sync])
    public struct file {
        handle: void*;
        failed: bool = false; // a write through write_str (std::write) failed; flush reports it
        turn: file_turn = file_turn::EITHER;
    }

    // what a file last did. C wants a seek between a read and a write of one FILE: without it glibc copes,
    // but musl writes in the wrong place and Windows loses what's written
    enum file_turn {
        EITHER, // nothing since the last seek
        READ,
        WRITE,
    }

    // open the file at path. mode: "r" reads; "w" writes, creating or emptying it; "a" appends,
    // creating it; "r+" reads and writes; "w+" empties it, then both; "a+" reads and appends
    public fn open(path: str, mode: str = "r") -> fs_error!file {
        return { handle: try c_open(path, c_mode(mode)) };
    }

    // open's mode for fopen, binary: "b" keeps Windows from turning "\n" into "\r\n" (elsewhere it
    // changes nothing)
    fn c_mode(mode: str) -> str {
        if (mode == "r") {
            return "rb";
        }
        if (mode == "w") {
            return "wb";
        }
        if (mode == "a") {
            return "ab";
        }
        if (mode == "r+") {
            return "r+b";
        }
        if (mode == "w+") {
            return "w+b";
        }
        if (mode == "a+") {
            return "a+b";
        }
        @panic("std::fs::open: mode is r, w, a, r+, w+ or a+");
    }

    // walks a file's lines (see lines)
    <A: std::mem::allocator>
    public struct file_lines {
        f: file*;
        allocator: A; // where each line goes
    }
}

// about to read or write: a seek to where it is, if it last did the other
attach fn take_turn(this: std::fs::file&, now: std::fs::file_turn) -> void {
    if (this.turn == now) {
        return; // (threads that all write to one file only read this)
    }
    if (this.turn != std::fs::file_turn::EITHER) {
        std::fs::c_seek(this.handle, 0, 1); // (a pipe can't, and has no position to be wrong)
    }
    this.turn = now;
}

// read up to buf.len bytes into buf: how many (0 at the end of the file)
public attach fn read(this: std::fs::file&, buf: u8[..]) -> std::fs::fs_error!usize {
    this.take_turn(std::fs::file_turn::READ);
    return std::fs::c_read(this.handle, buf);
}

// the rest of the file
<A: std::mem::allocator = std::mem::default_allocator>
public attach fn read_all(this: std::fs::file&, allocator: A = {}) -> std::fs::fs_error!std::string<A> {
    var out = std::string::new_in(move allocator);
    var buf: u8[4096];
    loop {
        val n = try this.read(buf[..]);
        if (n == 0) {
            return out;
        }
        out.append(@cast<str>(buf[0..n]));
    }
}

// the next line, without its "\n" (or "\r\n"); null at the end of the file. Any length, NUL bytes too
<A: std::mem::allocator = std::mem::default_allocator>
public attach fn read_line(this: std::fs::file&, allocator: A = {}) -> std::fs::fs_error!(std::string<A>?) {
    var out = std::string::new_in(move allocator);
    this.take_turn(std::fs::file_turn::READ);
    comptime if (@cfg("os", "windows")) {
        // no getline: a byte at a time
        var any = false;
        loop {
            val c = std::fs::win::fgetc(this.handle);
            if (c < 0) {
                break; // EOF, or an error
            }
            any = true;
            out.push(@cast<u8>(c));
            if (c == 10) {
                break;
            }
        }
        if (!any) {
            if (std::fs::ferror(this.handle) != 0) {
                return std::fs::fs_error::IO;
            }
            return null;
        }
    } else {
        // getline counts the bytes (fgets can't: it would stop the line at a NUL) and grows its
        // buffer, which C's malloc owns, so C's free gives it back
        var buf: u8* = @cast<u8*>(0);
        var cap: usize = 0;
        defer std::fs::free(buf as void*);
        loop {
            val n = std::fs::getline(&buf, &cap, this.handle);
            if (n > 0) {
                out.append(@cast<str>(@slice(buf, @cast<usize>(n))));
            }
            if (out.as_str().ends_with("\n") || std::fs::ferror(this.handle) == 0) {
                break; // a whole line, or the end of the file
            }
            // a signal came while it waited (reading a pipe or a terminal): go on
            if (!platform::interrupted()) {
                return std::fs::from_errno();
            }
            std::fs::clearerr(this.handle);
        }
        if (out.len() == 0) {
            return null;
        }
    }
    if (out.as_str().ends_with("\n")) {
        out.pop();
        if (out.as_str().ends_with("\r")) {
            out.pop();
        }
    }
    return out;
}

// for (line) in f.lines(): each line as read_line gives it, until the end (or a read error)
<A: std::mem::allocator = std::mem::default_allocator>
public attach fn lines(this: std::fs::file&, allocator: A = {}) -> std::fs::file_lines<A> {
    return { f: this as std::fs::file*, allocator: move allocator };
}

// the next line
<A: std::mem::allocator>
public attach fn next(this: std::fs::file_lines<A>&) -> std::string<A>? {
    return this.f->read_line(copy this.allocator) catch null;
}

// write data at the current position
public attach fn write(this: std::fs::file&, data: str) -> std::fs::fs_error!void {
    this.take_turn(std::fs::file_turn::WRITE);
    if (data.len > 0 && std::fs::fwrite(@cast<void*>(data.ptr), 1, data.len, this.handle) != data.len) {
        return std::fs::fs_error::IO;
    }
}

// write s: this makes a file a writer, for std::write. A failure shows at the next flush
public attach fn write_str(this: std::fs::file&, s: str) -> void {
    this.write(s) catch |e| {
        this.failed = true;
    };
}

// move to offset bytes from the start (or the current position, or the end): the new position
public attach fn seek(this: std::fs::file&, offset: i64, from: std::fs::seek_from = std::fs::seek_from::START) -> std::fs::fs_error!u64 {
    var whence = 0;
    if (from == std::fs::seek_from::CURRENT) {
        whence = 1;
    } else if (from == std::fs::seek_from::END) {
        whence = 2;
    }
    if (std::fs::c_seek(this.handle, offset, whence) != 0) {
        return std::fs::from_errno();
    }
    this.turn = std::fs::file_turn::EITHER;
    return this.position();
}

// the current position, in bytes from the start
public attach fn position(this: std::fs::file&) -> std::fs::fs_error!u64 {
    val n = std::fs::c_tell(this.handle);
    if (n < 0) {
        return std::fs::from_errno();
    }
    return @cast<u64>(n);
}

// write out what's buffered; IO if that (or an earlier std::write into the file) failed
public attach fn flush(this: std::fs::file&) -> std::fs::fs_error!void {
    if (std::fs::fflush(this.handle) != 0 || this.failed) {
        return std::fs::fs_error::IO;
    }
}

// closes the file (writing out what's buffered)
public attach fn delete(this: std::fs::file&) -> void {
    std::fs::fclose(this.handle);
}
