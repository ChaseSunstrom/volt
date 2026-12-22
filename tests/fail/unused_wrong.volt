// a type or global nothing uses is checked where it's written, as a fn is
type one = other;
type other = one;

val PAST: i8 = 3 * 100;

@attributes([@align(8192)])
struct page {
    x: i32;
}

struct holder {
    x: missing;
}

enum shape {
    ROUND: absent,
    FLAT,
}

fn main() -> void {
}
// error: is defined in terms of itself
// error: 300 doesn't fit in i8
// error: @align(8192): a struct's alignment is a power of two from 1 to 4096
// error: unknown type 'missing'
// error: unknown type 'absent'
