// a type after the digits, as Rust and C write it
fn main() -> void {
    val x = 10u8;
}
// error: number_suffix.volt:3:13: error: a number takes no type after its digits: 'u8'
// flags: --message-format short
