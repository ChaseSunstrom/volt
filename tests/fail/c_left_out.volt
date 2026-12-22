// a name (or a struct's member) of a C header's that has no Volt form: the error says why, as clang does when it knows
use { "c_left_out.h" } as c;

fn broken() -> void {
    val x = c::BROKEN;
}

fn statement() -> void {
    c::A_STATEMENT;
}

fn flag() -> void {
    val x = c::A_FLAG;
}

fn wide() -> void {
    val x = c::TOO_WIDE;
}

fn absent() -> void {
    val x = c::A_MACRO_CAL(1);
}

fn member(p: c::parts*) -> void {
    val x = p->low;
}

fn flexible(p: c::parts*) -> void {
    val x = p->rest;
}

fn long_double(p: c::parts*) -> void {
    val x = p->wide;
}

fn main() -> void {}
// error: unknown name 'BROKEN'
// error: clang says: use of undeclared identifier 'not_there'
// error: unknown name 'A_STATEMENT'
// error: it's a macro whose text is no expression or type by itself
// error: unknown name 'A_FLAG'
// error: the header defines it as nothing
// error: unknown name 'TOO_WIDE'
// error: its type is one Volt has none for
// error: did you mean 'A_MACRO_CALL'?
// error: c::parts has no field 'low'
// error: C reads and writes it: parts_get_low and parts_set_low, given the struct's address
// error: parts_get_rest and parts_set_rest
// error: it's there, of a type Volt has none for
