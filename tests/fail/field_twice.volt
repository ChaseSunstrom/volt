// two fields of one name: s.x could be either
struct s {
    x: i32;
    y: i32;
    x: f64;
}

fn main() -> void {
}
// error: field_twice.volt:5:5: error: 'x' is already a field of this struct
// flags: --message-format short
