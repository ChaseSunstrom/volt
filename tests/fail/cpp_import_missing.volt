// a C++ header that isn't there: said without the name of the file voltc gives clang
use cpp { "no_such_header_volt.hpp" } as c;
fn main() -> void {}
// error: libclang couldn't read these C++ headers: 'no_such_header_volt.hpp' file not found
// reject-stderr: volt_cpp_import
