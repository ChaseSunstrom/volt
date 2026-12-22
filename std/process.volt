// std::process: running programs (run, capture), the environment, arguments and exit.
// (Part of package std: the package loader wraps every file in `namespace std`.)

namespace process {
    // through the runtime (runtime/prelude.h), not a libc header: std is in every program, and a
    // #include there could clash with a user's own extern "C" declarations
    @attributes([@intrinsic("volt_exit")])
    fn c_exit(code: i32) -> never;
    @attributes([@intrinsic("volt_rt_argc")])
    fn c_argc() -> i32;
    @attributes([@intrinsic("volt_rt_arg")])
    fn c_arg(i: i32) -> str;
    @attributes([@intrinsic("volt_rt_os")])
    fn c_os() -> str;
    @attributes([@intrinsic("volt_rt_arch")])
    fn c_arch() -> str;
    @attributes([@intrinsic("volt_rt_flush_out")])
    fn c_flush_out() -> void;

    // the system this program was built for: "linux", "macos", "windows" or "freebsd" (what
    // @cfg("os", ...) tests at compile time)
    public fn os() -> str {
        return c_os();
    }

    // the CPU this program was built for: "x86_64", "aarch64", "riscv64", "x86" or "arm" (what
    // @cfg("arch", ...) tests at compile time)
    public fn arch() -> str {
        return c_arch();
    }

    // ends the program right away: scopes don't run their deletes or defers
    public fn exit(code: i32) -> never {
        c_exit(code);
    }

    // command-line arguments; arg(0) is the program itself
    public fn arg_count() -> usize {
        return @cast<usize>(c_argc());
    }

    // argument i (null past the last one)
    public fn arg(i: usize) -> str? {
        if (i >= arg_count()) {
            return null;
        }
        return c_arg(@cast<i32>(i));
    }
}

namespace process {
    extern "C" fn getenv(name: cstr) -> cstr?;
    extern "C" fn strlen(s: cstr) -> usize;
    extern "C" fn fork() -> i32;
    extern "C" fn execvp(file: cstr, argv: cstr?*) -> i32;
    extern "C" fn waitpid(pid: i32, status: i32*, options: i32) -> i32;
    extern "C" fn _exit(code: i32) -> never;
    extern "C" fn pipe(fds: i32*) -> i32;
    extern "C" fn pipe2(fds: i32*, flags: i32) -> i32; // Linux, FreeBSD
    extern "C" fn dup2(from: i32, to: i32) -> i32;
    extern "C" fn close(fd: i32) -> i32;
    extern "C" fn read(fd: i32, buf: void*, n: usize) -> isize;
    extern "C" fn write(fd: i32, buf: void*, n: usize) -> isize;
    extern "C" fn fcntl(fd: i32, cmd: i32, ...) -> i32;
    extern "C" fn sigemptyset(set: void*) -> i32;
    extern "C" fn sigaddset(set: void*, sig: i32) -> i32;
    extern "C" fn sigismember(set: void*, sig: i32) -> i32;
    extern "C" fn sigpending(set: void*) -> i32;
    extern "C" fn sigprocmask(how: i32, set: void*, old: void*) -> i32;
    extern "C" fn sigtimedwait(set: void*, info: void*, wait: std::time::timespec*) -> i32; // Linux, FreeBSD
    extern "C" fn poll(fds: pollfd*, n: u64, timeout: i32) -> i32;
    extern "C" fn setenv(name: cstr, value: cstr, overwrite: i32) -> i32;
    extern "C" fn unsetenv(name: cstr) -> i32;
    extern "C" fn getcwd(buf: u8*, size: usize) -> void*;
    extern "C" fn readlink(path: cstr, buf: u8*, n: usize) -> isize;
    extern "C" fn realpath(path: cstr, resolved: u8*) -> cstr?;
    extern "C" fn _NSGetExecutablePath(buf: u8*, size: u32*) -> i32;
    extern "C" fn sysctl(name: i32*, n: u32, old: void*, old_len: usize*, new: void*, new_len: usize) -> i32;
    extern "C" fn chdir(path: cstr) -> i32;

    // Windows (64-bit): kernel32 for the environment, the working directory, processes and pipes (and the
    // CRT for setting a variable: it keeps a copy of the environment for C code's getenv). Handles are
    // isize: INVALID_HANDLE_VALUE is -1
    namespace win {
        extern "C" fn _wputenv_s(name: u16*, value: u16*) -> i32;
        extern "C" fn GetEnvironmentVariableW(name: u16*, buf: u16*, room: u32) -> u32;
        extern "C" fn SetEnvironmentVariableW(name: u16*, value: u16*) -> i32;
        extern "C" fn GetCurrentDirectoryW(room: u32, buf: u16*) -> u32;
        extern "C" fn SetCurrentDirectoryW(path: u16*) -> i32;
        extern "C" fn GetModuleFileNameW(module: void*, buf: u16*, room: u32) -> u32;
        extern "C" fn GetLastError() -> u32;
        extern "C" fn SetLastError(code: u32) -> void;
        extern "C" fn malloc(n: usize) -> u8*;
        extern "C" fn CreateProcessW(app: void*, line: u16*, pa: void*, ta: void*, inherit: i32, flags: u32, env: void*, dir: void*, si: void*, pi: void*) -> i32;
        extern "C" fn WaitForSingleObject(h: isize, ms: u32) -> u32;
        extern "C" fn GetExitCodeProcess(h: isize, code: u32*) -> i32;
        extern "C" fn TerminateProcess(h: isize, code: u32) -> i32;
        extern "C" fn CloseHandle(h: isize) -> i32;
        extern "C" fn CreatePipe(r: isize*, w: isize*, sa: void*, size: u32) -> i32;
        extern "C" fn SetHandleInformation(h: isize, mask: u32, flags: u32) -> i32;
        extern "C" fn GetStdHandle(which: u32) -> isize;
        extern "C" fn GetCurrentProcess() -> isize;
        extern "C" fn DuplicateHandle(from: isize, h: isize, to: isize, out: isize*, access: u32, inherit: i32, options: u32) -> i32;
        extern "C" fn ReadFile(h: isize, buf: void*, n: u32, got: u32*, overlapped: void*) -> i32;
        extern "C" fn WriteFile(h: isize, buf: void*, n: u32, put: u32*, overlapped: void*) -> i32;

        // STARTUPINFOW
        extern struct startup_info {
            cb: u32 = 104; // its size
            reserved: usize = 0;
            desktop: usize = 0;
            title: usize = 0;
            x: u32 = 0;
            y: u32 = 0;
            x_size: u32 = 0;
            y_size: u32 = 0;
            x_chars: u32 = 0;
            y_chars: u32 = 0;
            fill: u32 = 0;
            flags: u32 = 0x100; // STARTF_USESTDHANDLES: the three below
            show_window: u16 = 0;
            reserved2_size: u16 = 0;
            reserved2: usize = 0;
            std_in: isize = 0;
            std_out: isize = 0;
            std_err: isize = 0;
        }

        // PROCESS_INFORMATION
        extern struct process_info {
            process: isize = 0;
            thread: isize = 0;
            pid: u32 = 0;
            tid: u32 = 0;
        }

        // SECURITY_ATTRIBUTES, for handles a child inherits
        extern struct security_attributes {
            size: u32 = 24;
            descriptor: usize = 0;
            inherit: i32 = 1;
        }
    }

    // Held while a child starts. On Windows it inherits every inheritable handle there is by then: the
    // pipes made for one child mustn't be open while another starts (it would hold them, and the first
    // child's reader would wait for that one to exit), so making them happens under it too. On macOS,
    // which can't make an fd close-on-exec in the call that opens it, so do opening and marking one.
    // ponytail: only std's own spawns take it; STARTUPINFOEX's handle list if other code spawns too
    var spawn_lock: i32 = 0;

    // poll.h's struct pollfd
    struct pollfd {
        fd: i32;
        events: i16;
        revents: i16;
    }

    // a call failed only because a signal handler ran (EINTR): try it again
    public fn interrupted() -> bool {
        return platform::interrupted();
    }

    // A pipe no other program started meanwhile inherits: both ends are closed by an exec (the child's
    // dup2 onto 0, 1 or 2 gives it the end it needs). Neither end is 0, 1 or 2 itself, which it would be
    // in a program running with one of those closed: the child's dup2s would overwrite it
    @attributes([@cfg("unix")])
    fn make_pipe(fds: i32[2]&) -> bool {
        comptime if (@cfg("os", "macos")) {
            std::thread::lock_word(&spawn_lock);
            val failed = pipe(&fds[0]) != 0;
            if (!failed) {
                fcntl(fds[0], 2, 1); // F_SETFD, FD_CLOEXEC
                fcntl(fds[1], 2, 1);
            }
            std::thread::unlock_word(&spawn_lock);
            if (failed) {
                return false;
            }
        } else {
            if (pipe2(&fds[0], platform::by_os(0x80000, 0, 0x100000, 0)) != 0) { // O_CLOEXEC
                return false;
            }
        }
        var ok = true;
        for (i) in 0..2 {
            if (fds[i] < 3) {
                val low = fds[i];
                fds[i] = fcntl(low, platform::by_os(1030, 67, 17, 0), 3); // F_DUPFD_CLOEXEC, from 3 up
                close(low);
                ok = ok && fds[i] >= 0;
            }
        }
        if (!ok) {
            close_pipe(fds);
        }
        return ok;
    }

    // wait for a child: how it ended
    @attributes([@cfg("unix")])
    fn wait_for(pid: i32) -> process_error!exit_status {
        var status: i32 = 0;
        while (waitpid(pid, &status, 0) < 0) {
            if (!interrupted()) {
                return process_error::SPAWN_FAILED;
            }
        }
        val sig = status & 127;
        if (sig == 0) {
            return { code: (status >> 8) & 255, signal: 0 };
        }
        return { code: 128 + sig, signal: sig };
    }

    // how a program ended (run_status)
    public struct exit_status {
        code: i32;   // its exit code, or 128 + signal as run gives it; on Windows a crash's is an
                     // NTSTATUS such as 0xC0000005 (access violation)
        signal: i32; // the signal that ended it (SIGABRT is 6, SIGSEGV 11), or 0 if it exited
    }

    // why a program couldn't be run
    public error process_error {
        SPAWN_FAILED, // not found, not executable, or out of processes
    }

    // an environment variable (valid until the environment changes)
    public fn env(name: str) -> str? {
        comptime if (@cfg("os", "windows")) {
            return win_env(name);
        } else {
            var n = std::string::from(name);
            val v = getenv(n.c_str()) ?? return null;
            return @cast<str>(@slice(@cast<u8*>(v), strlen(v)));
        }
    }

    // a value win_env has returned: Windows gives a copy in UTF-16, and env's caller holds a str, so its
    // UTF-8 stays here. The bytes come after this header. One of each value: asking again adds nothing
    struct env_text {
        next: env_text*;
        len: usize;
    }
    var env_texts: env_text* = null;
    var env_lock: i32 = 0; // guards the list

    // env, through GetEnvironmentVariableW
    @attributes([@cfg("os", "windows")])
    fn win_env(name: str) -> str? {
        var n = platform::wide(name) ?? return null;
        var buf: std::vec<u16> = {};
        loop {
            win::SetLastError(0); // (an empty value is 0 long, which alone doesn't say it's there)
            val need = win::GetEnvironmentVariableW(n.ptr, buf.ptr, @cast<u32>(buf.len));
            if (need == 0 && (buf.len == 0 || win::GetLastError() == 203)) { // ERROR_ENVVAR_NOT_FOUND
                return null;
            }
            // the length, or, when it doesn't fit, the room it needs
            if (@cast<usize>(need) < buf.len) {
                val a: std::mem::default_allocator = {};
                val text = platform::narrow(buf.ptr, @cast<usize>(need), a);
                return keep_env(text.as_str());
            }
            buf.resize(@cast<usize>(need), 0) catch @panic("out of memory");
        }
    }

    // text's copy in env_texts
    @attributes([@cfg("os", "windows")])
    fn keep_env(text: str) -> str {
        val header = @sizeof(env_text);
        std::thread::lock_word(&env_lock);
        defer std::thread::unlock_word(&env_lock);
        var t = env_texts;
        while (t != null) {
            val have = @cast<str>(@slice(@cast<u8*>(@cast<usize>(t) + header), t->len));
            if (have == text) {
                return have;
            }
            t = t->next;
        }
        val p = win::malloc(header + text.len);
        if (p == null) {
            @panic("out of memory");
        }
        t = @cast<env_text*>(p);
        t->next = env_texts;
        t->len = text.len;
        val bytes = @slice(@cast<u8*>(@cast<usize>(p) + header), text.len);
        for (b, i) in text {
            bytes[i] = b;
        }
        env_texts = t;
        return @cast<str>(bytes);
    }

    // set environment variable name to value, for this process and the programs it starts
    public fn set_env(name: str, value: str) -> void {
        comptime if (@cfg("os", "windows")) {
            var n = platform::wide(name) ?? return;
            var v = platform::wide(value) ?? return;
            win::_wputenv_s(n.ptr, v.ptr);
            if (value.len == 0) {
                win::SetEnvironmentVariableW(n.ptr, v.ptr); // the CRT took an empty value to mean remove
            }
        } else {
            var n = std::string::from(name);
            var v = std::string::from(value);
            setenv(n.c_str(), v.c_str(), 1);
        }
    }

    // remove environment variable name
    public fn unset_env(name: str) -> void {
        comptime if (@cfg("os", "windows")) {
            var n = platform::wide(name) ?? return;
            var none: u16 = 0;
            win::_wputenv_s(n.ptr, &none); // an empty value removes it
            // (one that was set to nothing the CRT doesn't have, so it leaves it to Windows)
            win::SetEnvironmentVariableW(n.ptr, @cast<u16*>(0));
        } else {
            var n = std::string::from(name);
            unsetenv(n.c_str());
        }
    }

    // the path of this program's executable, with symlinks resolved (null if the system won't say;
    // Linux, macOS, FreeBSD and Windows do)
    <A: std::mem::allocator = std::mem::default_allocator>
    public fn exe_path(allocator: A = {}) -> std::string<A>? {
        var buf: u8[4096];
        comptime if (@cfg("os", "macos")) {
            // the path it was started by, which may go through symlinks
            var size: u32 = 4096;
            if (_NSGetExecutablePath(&buf[0], &size) != 0) {
                return null;
            }
            var real: u8[4096];
            val r = realpath(@cast<cstr>(&buf[0]), &real[0]) ?? return null;
            return std::string::from(@cast<str>(@slice(@cast<u8*>(r), strlen(r))), copy allocator);
        } else if (@cfg("os", "freebsd")) {
            var mib: i32[4] = { 1, 14, 12, -1 }; // CTL_KERN, KERN_PROC, KERN_PROC_PATHNAME, this process
            var n: usize = 4096;
            if (sysctl(&mib[0], 4, @cast<void*>(&buf[0]), &n, @cast<void*>(0), 0) != 0 || n == 0) {
                return null;
            }
            return std::string::from(@cast<str>(@slice(&buf[0], n - 1)), copy allocator); // n counts the NUL
        } else if (@cfg("os", "windows")) {
            var wide: std::vec<u16> = {};
            wide.resize(32768, 0) catch @panic("out of memory"); // the longest path there is
            val n = @cast<usize>(win::GetModuleFileNameW(@cast<void*>(0), wide.ptr, 32768));
            if (n == 0 || n >= wide.len) {
                return null; // failed, or cut short
            }
            return platform::narrow(wide.ptr, n, copy allocator);
        } else {
            val n = readlink("/proc/self/exe", &buf[0], 4096);
            if (n <= 0 || n == 4096) {
                return null;
            }
            return std::string::from(@cast<str>(@slice(&buf[0], @cast<usize>(n))), copy allocator);
        }
    }

    // the working directory (where relative paths start)
    <A: std::mem::allocator = std::mem::default_allocator>
    public fn cwd(allocator: A = {}) -> std::string<A> {
        comptime if (@cfg("os", "windows")) {
            var buf: std::vec<u16> = {};
            buf.resize(260, 0) catch @panic("out of memory");
            loop {
                // the length, or, when it doesn't fit, the room it needs
                val n = @cast<usize>(win::GetCurrentDirectoryW(@cast<u32>(buf.len), buf.ptr));
                if (n == 0) {
                    @panic("std::process::cwd: the working directory can't be read");
                }
                if (n < buf.len) {
                    return platform::narrow(buf.ptr, n, move allocator);
                }
                buf.resize(n, 0) catch @panic("out of memory");
            }
        } else {
            var size: usize = 256;
            loop {
                val buf: u8* = allocator.malloc<u8>(size) catch @panic("out of memory");
                if (getcwd(buf, size) != null) {
                    val out = std::string::from(@cast<str>(@slice(buf, strlen(@cast<cstr>(buf)))), copy allocator);
                    allocator.free<u8>(buf, size);
                    return out;
                }
                val e = platform::errno();
                allocator.free<u8>(buf, size);
                if (e != 34) { // ERANGE: a bigger buffer helps; nothing else does
                    @panic("std::process::cwd: the working directory can't be read");
                }
                size *= 2;
            }
        }
    }

    // change the working directory to path
    public fn set_cwd(path: str) -> std::fs::fs_error!void {
        comptime if (@cfg("os", "windows")) {
            var p = platform::wide(path) ?? return std::fs::fs_error::BAD_PATH;
            if (win::SetCurrentDirectoryW(p.ptr) == 0) {
                return std::fs::from_win(win::GetLastError());
            }
        } else {
            var pb: u8[4096];
            if (chdir(try std::fs::c_text(path, pb[..])) != 0) {
                return std::fs::from_errno();
            }
        }
    }

    // run a program (found on PATH) and wait for it; its exit code, or 128 + signal
    public fn run(argv: str[..]) -> process_error!i32 {
        val s = try run_status(argv);
        return s.code;
    }

    // run a program (found on PATH) and wait for it: its exit code and the signal that ended it,
    // which run folds into one code (a crash can't be told from a program exiting 139 there)
    public fn run_status(argv: str[..]) -> process_error!exit_status {
        if (argv.len == 0) {
            return process_error::SPAWN_FAILED;
        }
        comptime if (@cfg("os", "windows")) {
            return run_windows(argv);
        } else if (@cfg("unix")) {
            c_flush_out(); // what's printed so far comes before what the child prints
            var own: i32[3] = { -1, -1, -1 };
            return wait_for(try posix_start(argv, &own));
        } else {
            return process_error::SPAWN_FAILED; // no OS: no programs to run
        }
    }

    // start argv through fork and exec, with io as its stdin, stdout and stderr (-1: this program's own).
    // Its pid
    @attributes([@cfg("unix")])
    fn posix_start(argv: str[..], io: i32[3]&) -> process_error!i32 {
        // all the child needs is made before the fork: in a program with threads it can't allocate
        var owned: std::vec<std::string> = {};
        for (a) in argv {
            if (a.contains("\0")) {
                return process_error::SPAWN_FAILED; // C would cut the argument short there
            }
            owned.push(std::string::from(a)) catch @panic("out of memory");
        }
        var ptrs: std::vec<cstr?> = {};
        for (s&) in owned.items() {
            ptrs.push(s.c_str()) catch @panic("out of memory");
        }
        ptrs.push(null) catch @panic("out of memory");
        val program = owned[0].c_str();
        // the child writes a byte here only when exec fails (a successful one closes it), which tells
        // "couldn't run it" from a program exiting 127
        var said: i32[2] = { -1, -1 };
        if (!make_pipe(&said)) {
            return process_error::SPAWN_FAILED;
        }
        comptime if (@cfg("os", "macos")) {
            std::thread::lock_word(&spawn_lock);
        }
        val pid = fork();
        if (pid == 0) {
            for (i) in 0..3 {
                if (io[i] >= 0) {
                    dup2(io[i], i); // (the copy stays open through exec)
                }
            }
            execvp(program, ptrs.ptr);
            var b: u8 = 1;
            write(said[1], &b, 1);
            _exit(127); // the child stops here
        }
        comptime if (@cfg("os", "macos")) {
            std::thread::unlock_word(&spawn_lock);
        }
        close(said[1]);
        var b: u8 = 0;
        var n: isize = -1;
        if (pid > 0) {
            n = read(said[0], &b, 1);
            while (n < 0 && interrupted()) {
                n = read(said[0], &b, 1);
            }
        }
        close(said[0]);
        if (pid < 0) {
            return process_error::SPAWN_FAILED;
        }
        if (n > 0) {
            wait_for(pid) catch return process_error::SPAWN_FAILED;
            return process_error::SPAWN_FAILED;
        }
        return pid;
    }

    // what a program printed, and how it ended
    <A: std::mem::allocator = std::mem::default_allocator>
    public struct output {
        code: i32;           // exit code, or 128 + signal
        signal: i32 = 0;     // the signal that ended it, or 0 if it exited (always 0 on Windows)
        out: std::string<A>; // its stdout
        err: std::string<A>; // its stderr
    }

    // run a program (found on PATH) with `input` as its stdin; waits and collects its output, in
    // memory from allocator
    <A: std::mem::allocator = std::mem::default_allocator>
    public fn capture(argv: str[..], input: str, allocator: A = {}) -> process_error!output<A> {
        if (argv.len == 0) {
            return process_error::SPAWN_FAILED;
        }
        comptime if (@cfg("os", "windows")) {
            return capture_windows(argv, input, move allocator);
        } else if (@cfg("unix")) {
            return capture_posix(argv, input, move allocator);
        } else {
            return process_error::SPAWN_FAILED; // no OS: no programs to run
        }
    }

    // capture, through fork and exec
    <A: std::mem::allocator>
    fn capture_posix(argv: str[..], input: str, allocator: A) -> process_error!output<A> {
        var inp: i32[2] = { -1, -1 };
        var outp: i32[2] = { -1, -1 };
        var errp: i32[2] = { -1, -1 };
        if (!make_pipe(&inp) || !make_pipe(&outp) || !make_pipe(&errp)) {
            close_all(&inp, &outp, &errp);
            return process_error::SPAWN_FAILED;
        }
        var io: i32[3] = { inp[0], outp[1], errp[1] };
        val pid = posix_start(argv, &io) catch |e| {
            close_all(&inp, &outp, &errp);
            return e;
        };
        // the child has its own copies of its ends
        close(inp[0]);
        close(outp[1]);
        close(errp[1]);
        var r: output<A> = { code: 0, out: std::string::new_in(copy allocator), err: std::string::new_in(move allocator) };
        pump(inp[1], outp[0], errp[0], input, &r);
        val s = try wait_for(pid);
        r.code = s.code;
        r.signal = s.signal;
        return r;
    }

    // feed the child its input while collecting its stdout and stderr, all at once: a child
    // blocked writing one pipe never waits on us reading another. Closes the three fds.
    <A: std::mem::allocator>
    fn pump(inp: i32, outp: i32, errp: i32, input: str, r: output<A>&) -> void {
        var fds: pollfd[3];
        fds[0] = { fd: inp, events: 4, revents: 0 }; // POLLOUT
        fds[1] = { fd: outp, events: 1, revents: 0 }; // POLLIN
        fds[2] = { fd: errp, events: 1, revents: 0 };
        var hush: sigpipe_hush = {};
        if (input.len == 0) {
            close(inp);
            fds[0].fd = -1; // poll skips negative fds
        } else {
            // writes don't wait: POLLOUT promises room for 512 bytes only (on macOS and FreeBSD), and a
            // longer write would wait for a child that's waiting for us to read what it prints
            fcntl(inp, 4, platform::by_os(0x800, 4, 4, 0)); // F_SETFL, O_NONBLOCK
            hush_sigpipe(inp, &hush);
        }
        var broken = false; // a write found no reader (EPIPE)
        var sent: usize = 0;
        var buf: u8[4096];
        while (fds[0].fd >= 0 || fds[1].fd >= 0 || fds[2].fd >= 0) {
            if (poll(&fds[0], 3, -1) < 0) {
                if (interrupted()) {
                    continue;
                }
                break;
            }
            if (fds[0].revents != 0) {
                // no POLLOUT: POLLERR or POLLHUP, the child closed its stdin
                var done = (fds[0].revents & 4) == 0;
                if (!done) {
                    var len = input.len - sent;
                    if (len > 65536) {
                        len = 65536;
                    }
                    val n = write(inp, @cast<void*>(input.ptr + sent), len);
                    if (n > 0) {
                        sent += @cast<usize>(n);
                    } else if (!interrupted() && platform::errno() != platform::by_os(11, 35, 35, 0)) { // EAGAIN
                        broken = platform::errno() == 32;
                        done = true;
                    }
                }
                if (done || sent == input.len) {
                    close(inp);
                    fds[0].fd = -1;
                }
            }
            for (i) in 1..3 {
                if (fds[i].fd < 0 || fds[i].revents == 0) {
                    continue;
                }
                val n = read(fds[i].fd, &buf, 4096);
                if (n > 0) {
                    val got = @cast<str>(@slice(&buf[0], @cast<usize>(n)));
                    if (i == 1) {
                        r.out.append(got);
                    } else {
                        r.err.append(got);
                    }
                } else if (n == 0 || !interrupted()) {
                    close(fds[i].fd);
                    fds[i].fd = -1;
                }
            }
        }
        for (f&) in fds {
            if (f.fd >= 0) {
                close(f.fd);
            }
        }
        if (input.len > 0) {
            unhush_sigpipe(&hush, broken);
        }
    }

    // what hush_sigpipe changed (the system's sigset_t is 128 bytes at most)
    struct sigpipe_hush {
        old: u64[16] = {};     // the signals this thread blocked before
        pending: bool = false; // a SIGPIPE was waiting already
    }

    // A child that exits without reading its input mustn't take us down with SIGPIPE, which a write to
    // its pipe then raises. The disposition (SIG_IGN) belongs to the whole process, and other threads may
    // be starting programs too, so it stays as it is: macOS turns the signal off for this pipe, and
    // elsewhere it goes to the thread that wrote, which blocks it until unhush_sigpipe takes it back
    @attributes([@cfg("unix")])
    fn hush_sigpipe(fd: i32, h: sigpipe_hush&) -> void {
        comptime if (@cfg("os", "macos")) {
            fcntl(fd, 73, 1); // F_SETNOSIGPIPE
        } else {
            var set: u64[16];
            sigpending(@cast<void*>(&set));
            h.pending = sigismember(@cast<void*>(&set), 13) == 1;
            sigemptyset(@cast<void*>(&set));
            sigaddset(@cast<void*>(&set), 13);
            sigprocmask(platform::by_os(0, 1, 1, 0), @cast<void*>(&set), @cast<void*>(&h.old)); // SIG_BLOCK
        }
    }

    @attributes([@cfg("unix")])
    fn unhush_sigpipe(h: sigpipe_hush&, raised: bool) -> void {
        comptime if (!@cfg("os", "macos")) {
            if (raised && !h.pending) {
                var set: u64[16];
                sigemptyset(@cast<void*>(&set));
                sigaddset(@cast<void*>(&set), 13);
                var now: std::time::timespec = { sec: 0, nsec: 0 };
                comptime if (@cfg("os", "linux") && @cfg("pointer_bits", "32")) {
                    while (platform::syscall(421, @cast<void*>(&set), @cast<void*>(0), @cast<void*>(&now), 8) < 0 && interrupted()) {} // rt_sigtimedwait_time64
                } else {
                    while (sigtimedwait(@cast<void*>(&set), @cast<void*>(0), &now) < 0 && interrupted()) {}
                }
            }
            sigprocmask(platform::by_os(2, 3, 3, 0), @cast<void*>(&h.old), @cast<void*>(0)); // SIG_SETMASK
        }
    }

    // close the ends of these pipes that were opened (-1 marks one that wasn't)
    @attributes([@cfg("unix")])
    fn close_all(a: i32[2]&, b: i32[2]&, c: i32[2]&) -> void {
        close_pipe(a);
        close_pipe(b);
        close_pipe(c);
    }

    @attributes([@cfg("unix")])
    fn close_pipe(p: i32[2]&) -> void {
        for (fd) in *p {
            if (fd >= 0) {
                close(fd);
            }
        }
    }

    // argv as one Windows command line, each argument quoted so that the C runtime's parser
    // (CommandLineToArgvW's rules) gives the program back the same arguments
    public fn windows_args(argv: str[..]) -> std::string {
        var out = std::string::from("");
        for (a, i) in argv {
            if (i > 0) {
                out.push(' ');
            }
            var plain = a.len > 0;
            for (c) in a {
                if (c == ' ' || c == '\t' || c == '\n' || c == 11 || c == '"') {
                    plain = false;
                }
            }
            if (plain) {
                out.append(a);
                continue;
            }
            // backslashes are literal, but for those before a quote: each one doubles, and one more
            // escapes the quote itself
            out.push('"');
            var slashes: usize = 0;
            for (c) in a {
                if (c == '\\') {
                    slashes += 1;
                    continue;
                }
                if (c == '"') {
                    slashes = slashes * 2 + 1;
                }
                for (k) in 0..slashes {
                    out.push('\\');
                }
                slashes = 0;
                out.push(c);
            }
            for (k) in 0..slashes * 2 {
                out.push('\\'); // before the closing quote
            }
            out.push('"');
        }
        return out;
    }

    // Windows: start argv (CreateProcessW searches PATH) with these as its stdin, stdout and stderr
    // (inheritable handles); the process's handle, or 0. Under spawn_lock
    @attributes([@cfg("os", "windows")])
    fn win_start(argv: str[..], std_in: isize, std_out: isize, std_err: isize) -> isize {
        // a .bat or .cmd runs through cmd.exe, which reads the line by its own rules, not the ones
        // windows_args quotes for (an argument could become a command): refused. Windows drops a
        // name's trailing dots and spaces, so "x.bat." is one too
        var prog = argv[0];
        while (prog.len > 0 && (prog[prog.len - 1] == '.' || prog[prog.len - 1] == ' ')) {
            prog = prog[0..prog.len - 1];
        }
        if (prog.len >= 4) {
            val ext = prog[prog.len - 4..prog.len];
            if (ext.eq_ignore_case(".bat") || ext.eq_ignore_case(".cmd")) {
                return 0;
            }
        }
        val args = windows_args(argv);
        var line = platform::wide(args.as_str()) ?? return 0; // (a NUL would cut it short)
        var si: win::startup_info = { std_in: std_in, std_out: std_out, std_err: std_err };
        var pi: win::process_info = {};
        val none = @cast<void*>(0);
        if (win::CreateProcessW(none, line.ptr, none, none, 1, 0, none, none, @cast<void*>(&si), @cast<void*>(&pi)) == 0) {
            return 0;
        }
        win::CloseHandle(pi.thread);
        return pi.process;
    }

    // wait for a process and close its handle: its exit code
    @attributes([@cfg("os", "windows")])
    fn win_wait(h: isize) -> i32 {
        win::WaitForSingleObject(h, 0xffffffff); // INFINITE
        var code: u32 = 0;
        win::GetExitCodeProcess(h, &code);
        win::CloseHandle(h);
        return @cast<i32>(code);
    }

    // an inheritable copy of this process's stdin, stdout or stderr (0 when it has none)
    @attributes([@cfg("os", "windows")])
    fn win_inheritable(which: u32) -> isize {
        val h = win::GetStdHandle(which);
        var copy_of: isize = 0;
        if (h == 0 || h == -1) {
            return 0;
        }
        val me = win::GetCurrentProcess();
        if (win::DuplicateHandle(me, h, me, &copy_of, 0, 1, 2) == 0) { // DUPLICATE_SAME_ACCESS
            return 0;
        }
        return copy_of;
    }

    @attributes([@cfg("os", "windows")])
    fn win_close(h: isize) -> void {
        if (h != 0 && h != -1) {
            win::CloseHandle(h);
        }
    }

    // run, through CreateProcessW: the child gets this program's stdin, stdout and stderr
    @attributes([@cfg("os", "windows")])
    fn run_windows(argv: str[..]) -> process_error!exit_status {
        c_flush_out(); // what's printed so far comes before what the child prints
        std::thread::lock_word(&spawn_lock);
        val i = win_inheritable(0xfffffff6); // STD_INPUT_HANDLE
        val o = win_inheritable(0xfffffff5); // STD_OUTPUT_HANDLE
        val e = win_inheritable(0xfffffff4); // STD_ERROR_HANDLE
        val h = win_start(argv, i, o, e);
        win_close(i);
        win_close(o);
        win_close(e);
        std::thread::unlock_word(&spawn_lock);
        if (h == 0) {
            return process_error::SPAWN_FAILED;
        }
        return { code: win_wait(h), signal: 0 };
    }

    // write input to the child's stdin, then close it (on a thread of its own)
    @attributes([@cfg("os", "windows")])
    fn win_feed(h: isize, input: str) -> void {
        var sent: usize = 0;
        while (sent < input.len) {
            var n = input.len - sent;
            if (n > 65536) {
                n = 65536;
            }
            var put: u32 = 0;
            if (win::WriteFile(h, @cast<void*>(input.ptr + sent), @cast<u32>(n), &put, @cast<void*>(0)) == 0) {
                break; // the child closed its stdin
            }
            sent += @cast<usize>(put);
        }
        win::CloseHandle(h);
    }

    // read a pipe to its end (the child closed its side), then close it
    <A: std::mem::allocator>
    fn win_drain(h: isize, into: std::string<A>&) -> void {
        var buf: u8[4096];
        loop {
            var got: u32 = 0;
            if (win::ReadFile(h, @cast<void*>(&buf[0]), 4096, &got, @cast<void*>(0)) == 0 || got == 0) {
                break;
            }
            into.append(@cast<str>(@slice(&buf[0], @cast<usize>(got))));
        }
        win::CloseHandle(h);
    }

    // a thread that couldn't start: close the handle it would have, and say so
    @attributes([@cfg("os", "windows")])
    fn not_started(h: isize, started: bool&) -> std::thread::thread {
        win::CloseHandle(h);
        *started = false;
        return {};
    }

    // capture, through CreateProcessW and three pipes. Windows can't poll pipes: one thread feeds
    // the input and another reads stderr while this one reads stdout, so the child never waits on
    // us. The stderr thread collects into its own string (allocator may not be safe across threads)
    <A: std::mem::allocator>
    fn capture_windows(argv: str[..], input: str, allocator: A) -> process_error!output<A> {
        // ends: the child's stdin (read, write), stdout (read, write), stderr (read, write)
        var ends: isize[6] = { 0, 0, 0, 0, 0, 0 };
        var sa: win::security_attributes = {};
        std::thread::lock_word(&spawn_lock);
        var h: isize = 0;
        if (win::CreatePipe(&ends[0], &ends[1], @cast<void*>(&sa), 0) != 0 && win::CreatePipe(&ends[2], &ends[3], @cast<void*>(&sa), 0) != 0 && win::CreatePipe(&ends[4], &ends[5], @cast<void*>(&sa), 0) != 0) {
            // our ends stay here
            win::SetHandleInformation(ends[1], 1, 0); // HANDLE_FLAG_INHERIT
            win::SetHandleInformation(ends[2], 1, 0);
            win::SetHandleInformation(ends[4], 1, 0);
            h = win_start(argv, ends[0], ends[3], ends[5]);
        }
        // the child has its own copies of its ends
        win_close(ends[0]);
        win_close(ends[3]);
        win_close(ends[5]);
        std::thread::unlock_word(&spawn_lock);
        if (h == 0) {
            win_close(ends[1]);
            win_close(ends[2]);
            win_close(ends[4]);
            return process_error::SPAWN_FAILED;
        }
        var r: output<A> = { code: 0, out: std::string::new_in(copy allocator), err: std::string::new_in(move allocator) };
        var errs = std::string::from("");
        {
            val inp = ends[1];
            val errp = ends[4];
            var feeder: std::thread::thread = {};
            var reader: std::thread::thread = {};
            var started = true;
            if (input.len == 0) {
                win::CloseHandle(inp);
            } else {
                feeder = std::thread::spawn(|inp, input| () {
                    win_feed(inp, input);
                }) catch |x| not_started(inp, &started);
            }
            if (started) {
                reader = std::thread::spawn(|errp, errs&| () {
                    win_drain(errp, &errs);
                }) catch |x| not_started(errp, &started);
            } else {
                win::CloseHandle(errp);
            }
            if (!started) {
                // no thread for it: stop the child, so the one that did start finishes
                win::TerminateProcess(h, 1);
                win::CloseHandle(ends[2]);
                win_wait(h);
                return process_error::SPAWN_FAILED;
            }
            win_drain(ends[2], &r.out);
        } // the threads are joined here
        r.err.append(errs.as_str());
        r.code = win_wait(h);
        return r;
    }
}
