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
fn i(n: i32) -> void { val x = c::with_level(n); }
fn j(n: i32) -> void { val x = c::cells_of(n); }
fn k(n: i32) -> void { val x = c::stated(n); }
fn l(n: i32) -> void { val x = c::its_own(n); }
fn m(n: i32) -> void { val x = c::its_text(n); }
fn o() -> void { val x = c::STATED; }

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
// error: with_level(int) points to a compound literal (struct opts)
// error: cells_of(int) points to a compound literal (int[2])
// error: stated(int) points to a compound literal (struct opts)
// error: its_own(int) points to the macro's variable t_, which is gone once the C function making the call returns
// error: its_text(int) points to the macro's variable s_
// error: unknown name 'STATED'
// error: it points to the macro's variable t_, which is gone once the C function reading it returns: make one in Volt
