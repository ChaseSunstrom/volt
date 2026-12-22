// @cast to a plain enum at compile time is the variant with that number; there has to be one
enum color: u8 { RED = 1, BLUE = 200 }

fn main() -> void {
    comptime val c = @cast<color>(7);
}
// error: color has no variant whose number is 7
