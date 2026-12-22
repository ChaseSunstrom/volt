// C's sigset_t, a typedef of a name reserved to C (glibc's __sigset_t, macOS's __darwin_sigset_t), used
// as the system's header declares it. (Windows has no signal sets.)
// os: linux macos freebsd
use std::io;
use { "c_signal_set.h" } as c;

fn main() -> void {
    var set: c::sigset_t = c::no_signals();
    c::sigaddset(&set, c::SIGTERM);
    std::println("{} {}", c::sigismember(&set, c::SIGTERM), c::sigismember(&set, c::SIGINT));
}
// expect: 1 0
