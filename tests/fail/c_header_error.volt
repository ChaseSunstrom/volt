// a C header with a mistake in it: using what the mistake hides says where in the header it is
use { "c_header_error.h" } as c;

fn main() -> void {
    val x = c::before(1) + c::after(2);
    c::broken(3);
}
// error: unknown name 'broken'
// error: c_header_error.h:3: unknown type name 'missing_type'
