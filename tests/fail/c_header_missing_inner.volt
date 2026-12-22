// a C header that includes one that isn't there: the error names both
use { "c_header_missing_inner.h" } as c;
fn main() -> void {}
// error: c_header_missing_inner.h:2
// error: c_no_such_inner.h
