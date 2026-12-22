// a #define of two values with a comma between them is no value (not the second one)
use { "c_macro_list.h" } as c;

fn list() -> void {
    val d = c::DIMS;
}

fn named() -> void {
    val d = c::SAME_DIMS;
}

fn main() -> void {
    val last: i32 = c::LAST;
    val width: i32 = c::WIDTH;
}
// error: unknown name 'DIMS'
// error: unknown name 'SAME_DIMS'
// error: it's a macro whose text is no expression or type by itself
