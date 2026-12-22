// an ABI that isn't C's was taken for C's without a word
extern "stdcall" fn f() -> void;

fn main() -> void {
}
// error: extern_abi.volt:2:8: error: C's is the only ABI extern takes
// flags: --message-format short
