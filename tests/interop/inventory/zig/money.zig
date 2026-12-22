//! money, as inventory.zig re-exports it
pub const Currency = enum { usd, eur, @"defer" };

/// a Point like inventory.zig's, by the same name
pub const Point = struct { x: f64, y: f64 };

pub const Money = struct {
    cents: i64,
    cur: Currency,

    pub fn of(cents: i64, cur: Currency) Money {
        return .{ .cents = cents, .cur = cur };
    }

    pub fn plus(a: Money, b: Money) error{Mixed}!Money {
        if (a.cur != b.cur) return error.Mixed;
        return .{ .cents = a.cents + b.cents, .cur = a.cur };
    }
};
