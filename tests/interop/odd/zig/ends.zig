//! What odd.zig's methods hand their values to.
const Buf = @import("odd.zig").Buf;

pub fn total(b: Buf) u32 {
    var t: u32 = 0;
    for (b.data) |x| {
        t += x;
    }
    return t;
}

pub fn end(b: Buf) void {
    var s = b;
    s.deinit();
}

pub const enders = [_]*const fn (Buf) void{end};
