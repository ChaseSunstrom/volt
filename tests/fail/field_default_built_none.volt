// a built struct's field takes @field_default from one with no default: only a literal that leaves
// the field out is an error
struct bare { n: i32; m: i32?; }

comptime fn copied(T: type) -> type {
    return struct {
        comptime for (f) in @typeinfo(T).fields {
            f.name: f.field_type = @field_default(T, f.name);
        }
    };
}

fn main() -> void {
    val given: copied(bare) = { n: 1 };
    val left: copied(bare) = {};
}
// error: bare's field 'n' has no default
