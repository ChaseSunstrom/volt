//! What tests/interop/odd/zig/main.volt imports: methods that take self by value, of a type that
//! frees what it holds, and members the compiler or Volt can't take.
const std = @import("std");
const ends = @import("ends.zig");
const Allocator = std.mem.Allocator;

pub const Buf = struct {
    const Self = @This();
    data: []u32,
    more: std.ArrayList(u32) = .empty,
    note: Note = .{ .n = 2 },
    gpa: Allocator,

    pub fn init(gpa: Allocator, n: usize) !Buf {
        const d = try gpa.alloc(u32, n);
        @memset(d, 3);
        return .{ .data = d, .gpa = gpa };
    }
    pub fn deinit(self: *Buf) void {
        self.gpa.free(self.data);
        self.more.deinit(self.gpa);
    }

    // these only read, whatever they call: the value is lent
    pub fn sum(self: Buf) u32 {
        var t: u32 = 0;
        for (self.data) |x| t += x;
        return t;
    }
    pub fn twice(self: Self) u32 {
        const n = self.sum();
        return @max(n, 1) + ends.total(self) + self.half() * 0;
    }
    fn half(self: Self) u32 {
        return @divTrunc(self.sum(), 2) + self.note.value();
    }
    pub fn has(self: Buf, x: u32) bool {
        const found = std.mem.indexOfScalar(u32, self.data, x);
        return if (found) |i| self.data[i] == x else false;
    }

    // these end it, each through something of another kind: the value moves to them
    fn release(self: Buf) void {
        var s = self;
        s.deinit();
    }
    pub fn byHelper(self: Buf) u32 {
        defer self.release();
        return self.sum();
    }
    pub fn byFile(self: Buf) u32 {
        const n = self.sum();
        ends.end(self);
        return n;
    }
    pub fn byAlias(self: Buf) u32 {
        const done = Buf.release;
        defer done(self);
        return self.sum();
    }
    pub fn byPointer(self: Buf) u32 {
        const n = self.sum();
        ends.enders[0](self);
        return n;
    }
    pub fn byField(self: Buf) u32 {
        const n = self.sum();
        var s = self;
        s.more.clearAndFree(s.gpa);
        s.gpa.free(s.data);
        return n;
    }
    // (the list grows: its memory moves, and is freed here)
    pub fn byGrowing(self: Buf) usize {
        var s = self;
        s.more.append(s.gpa, 1) catch return 0;
        const n = s.more.items.len;
        ends.end(s);
        return n;
    }
    // kept, and freed later
    pub fn byKeeping(self: Buf) u32 {
        kept = self;
        return self.sum();
    }
};

const Note = struct {
    n: u32,
    fn value(self: Note) u32 {
        return self.n;
    }
};

var kept: ?Buf = null;

pub fn freeKept() u32 {
    var k = kept orelse return 0;
    kept = null;
    defer k.deinit();
    return k.sum();
}

/// An enum whose values an i64 doesn't hold.
pub const Level = enum(u64) {
    low,
    high = 0xffff_ffff_ffff_ffff,

    pub fn flip(self: Level) Level {
        return if (self == .low) .high else .low;
    }
};

pub const At = struct { level: Level, n: u8 };

pub fn at(n: u8) At {
    return .{ .level = .high, .n = n };
}

/// Zig reads a fn's body once it's called: the glue's call finds these don't compile.
pub fn unfinished(x: i32) i32 {
    _ = x;
    @compileError("not written yet");
}
pub fn mistaken(x: i32) i32 {
    return x.len;
}

pub fn fine() i32 {
    return 7;
}

/// Names that are one in Volt: match is a word of its own there.
pub const Pair = struct {
    match: i32,
    match_: i32,
};
pub fn pair(match: i32, match_: i32) Pair {
    return .{ .match = match - match_, .match_ = 0 };
}
