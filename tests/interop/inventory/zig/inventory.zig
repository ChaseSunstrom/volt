//! What tests/interop/inventory/zig/main.volt imports: a small library of the everyday kind, with
//! the names Volt can't take as they are (Zig's own @"quoted" ones, two types called Point).
const std = @import("std");

pub const money = @import("money.zig");
pub const Currency = money.Currency;

/// where an item is kept
pub const Place = enum(u8) {
    shelf = 1,
    /// at the back
    @"return" = 4,
    type,
    _,
};

pub const Point = struct { x: i32 = 0, y: i32 = 0 };

pub const Item = struct {
    id: u32,
    price: f64,
    @"error": bool = false,
};

pub const max_items: usize = 2;
pub const motto = "hé \"q\" {}";

pub const Inventory = struct {
    const Self = @This();

    /// a type of the inventory's own
    pub const Stats = struct {
        count: usize,
        total: f64,
    };

    gpa: std.mem.Allocator,
    names: std.ArrayList([]u8),
    items: std.ArrayList(Item),

    pub fn init(gpa: std.mem.Allocator) Self {
        return .{ .gpa = gpa, .names = .empty, .items = .empty };
    }

    pub fn deinit(self: *Self) void {
        for (self.names.items) |n| self.gpa.free(n);
        self.names.deinit(self.gpa);
        self.items.deinit(self.gpa);
    }

    pub fn add(self: *Self, name: []const u8, price: f64) error{ BadName, Full, OutOfMemory }!u32 {
        if (name.len == 0) return error.BadName;
        if (self.items.items.len >= max_items) return error.Full;
        const n = try self.gpa.dupe(u8, name);
        errdefer self.gpa.free(n);
        try self.names.append(self.gpa, n);
        const id: u32 = @intCast(self.items.items.len);
        try self.items.append(self.gpa, .{ .id = id, .price = price });
        return id;
    }

    // (self by value: these only read it)
    pub fn len(self: Self) usize {
        return self.items.items.len;
    }

    pub fn nameOf(self: Self, id: u32) error{NotFound}![]const u8 {
        if (id >= self.names.items.len) return error.NotFound;
        return self.names.items[id];
    }

    pub fn all(self: *const Self) []const Item {
        return self.items.items;
    }

    pub fn stats(self: *const Self) Stats {
        var t: f64 = 0;
        for (self.items.items) |i| t += i.price;
        return .{ .count = self.items.items.len, .total = t };
    }

    // (and these end it: one hands on what it holds, the other frees it)
    pub fn into(self: Self) Self {
        return self;
    }

    pub fn finish(self: Self) usize {
        var end = self;
        defer end.deinit();
        return end.len();
    }
};

pub fn quote(gpa: std.mem.Allocator, s: []const u8) ![]u8 {
    return std.fmt.allocPrint(gpa, "«{s}»", .{s});
}

pub fn @"match"(a: i32, @"fn": i32) bool {
    return a == @"fn";
}

pub fn @"größe"(@"länge": i32) i32 {
    return @"länge" * 2;
}

pub fn swapPoint(p: Point) Point {
    return .{ .x = p.y, .y = p.x };
}

pub fn len2(p: money.Point) f64 {
    return @sqrt(p.x * p.x + p.y * p.y);
}

pub fn each(xs: []const i32, f: *const fn (i32) void) void {
    for (xs) |x| f(x);
}

pub fn placeName(p: Place) []const u8 {
    return switch (p) {
        .shelf => "shelf",
        .@"return" => "return",
        .type => "type",
        _ => "other",
    };
}
