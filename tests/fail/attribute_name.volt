// an attribute without its @ named a value of a library's, and did nothing
@attributes([inline])
fn f() -> void {
}

fn main() -> void {
    f();
}
// error: attribute_name.volt:2:14: error: an attribute of Volt's own is written @inline
// flags: --message-format short
