// a C macro whose value points to a compound literal, or at other memory of the function it's
// expanded in, is left out: that function is one of Volt's, and the memory is gone when it returns
use { "c_literal_macros.h" } as c;

fn a() -> void { val x = c::DEFAULT_OPTS; }
fn b() -> void { val x = c::AS_CONST; }
fn d() -> void { val x = c::TEXT; }
fn e() -> void { val x = c::CONFIG; }
fn f() -> void { val x = c::CELLS; }
fn g(n: i32) -> void { val x = c::err2str(n); }
fn h(n: usize) -> void { val x = c::scratch(n); }

fn main() -> void {}
// error: unknown name 'DEFAULT_OPTS'
// error: it points to a compound literal (struct opts), which is gone once the C function reading it returns: make one in Volt
// error: unknown name 'AS_CONST'
// error: unknown name 'TEXT'
// error: it points to a compound literal (char[8])
// error: unknown name 'CONFIG'
// error: unknown name 'CELLS'
// error: it points to the struct row row_of returns
// error: err2str(int) points to a compound literal (char[8]), which is gone once the C function making the call returns
// error: ) points to alloca's memory
// error: call what the macro calls, with memory of your own
