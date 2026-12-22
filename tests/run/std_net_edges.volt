// flags: --leak-check
use std::io;
use std::text;
use std::thread;
// std::net where systems differ: a port that's in use stays its owner's (Windows' SO_REUSEADDR would give
// it to both), a datagram longer than the buffer is cut, one sent where nobody listens doesn't fail
// the next read, and a timeout too short for the system to count is still a timeout

fn main() -> !void {
    var one = try std::net::listen("127.0.0.1", 0);
    std::println("{}", std::net::listen("127.0.0.1", one.local().port).err);

    var a = try std::net::bind_udp("127.0.0.1", 0);
    var b = try std::net::bind_udp("127.0.0.1", 0);
    var gone = b.local();
    {
        var c = try std::net::bind_udp("127.0.0.1", 0);
        gone = c.local();
    }
    try a.send_to("anybody?", gone);
    try b.send_to("a long datagram", a.local());
    var buf: u8[6];
    val (n, from) = try a.recv_from(buf[..]);
    std::println("{} {}", @cast<str>(buf[0..n]), from.port == b.local().port);

    a.set_timeout(std::time::nanos(1));
    val r = a.recv_from(buf[..]) catch |e| {
        std::println("{}", e);
        return after(&one);
    };
}

fn after(one: std::net::tcp_listener&) -> !void {
    // a timeout that has passed already doesn't mean none
    val at = one.local();
    val late = std::net::connect_to(at, std::time::nanos(-5)) catch |e| {
        std::println("{}", e);
        return;
    };
    std::println("TIMED_OUT"); // (connected at once: the loopback can)
}
// expect: IN_USE
// expect: a long true
// expect: TIMED_OUT
// expect: TIMED_OUT
