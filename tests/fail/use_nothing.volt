// a `use` that names nothing says so, with the name it may have meant
use std::nothing;
use std::strng;
use nowhere::at_all;

fn main() -> void {}
// error: there's no std::nothing to use
// error: there's no std::strng to use
// error: did you mean 'string'?
// error: there's no nowhere to use
