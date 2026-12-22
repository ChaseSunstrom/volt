// single quotes around a string, as Python and JavaScript allow
use std::io;

fn main() -> void {
    std::println('hello');
}
// error: char_literal_string.volt:5:18: error: a char literal holds one character
// flags: --message-format short
