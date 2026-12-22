// two variants of one name: e::A could be either
enum e {
    A,
    B,
    A,
}

fn main() -> void {
}
// error: variant_twice.volt:5:5: error: 'A' is already a variant of this enum
// flags: --message-format short
