// @field_default(T, f.name) as a default in a struct built at compile time: any default T gives, made
// again for each literal that leaves the field out; and at compile time itself
use std::io;

val STEP: i32 = 3;

struct opts {
    width: i64 = 40 * 2;
    title: str = "untitled";
    owner: std::string = std::string::from("nobody");
    tags: std::vec<i32> = {};
    step: (i32, bool) = (STEP, true);
    note: str?;
}

comptime fn with_id(T: type) -> type {
    return struct {
        id: u32;
        comptime for (f) in @typeinfo(T).fields {
            f.name: f.field_type = @field_default(T, f.name);
        }
    };
}

// a default for a field without one
struct bare { n: i32; }
comptime fn copied(T: type) -> type {
    return struct {
        comptime for (f) in @typeinfo(T).fields {
            f.name: f.field_type = @field_default(T, f.name);
        }
    };
}

comptime val WIDTH = @field_default(opts, "width");

fn main() -> void {
    var a: with_id(opts) = { id: 1 };
    val b: with_id(opts) = { id: 2, title: "b", tags: {} };
    a.owner.append("!");
    a.tags.push(4) catch {};
    std::println("{} {} {} {} {} {} {}", a.id, a.width, a.title, a.owner, a.tags.len, a.step.0, a.note);
    std::println("{} {} {} {} {}", b.id, b.title, b.owner, b.tags.len, b.step.1);
    val c: copied(bare) = { n: 5 };
    std::println("{} {}", c.n, WIDTH);
}
// expect: 1 80 untitled nobody! 1 3 null
// expect: 2 b nobody 0 true
// expect: 5 80
