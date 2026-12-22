// {:c} without std, where the C runtime formats: a number past U+10FFFF is no character (U+FFFD)
// whatever its low 32 bits are, as std::fmt has it

fn main() -> void {
    val wide: i64 = 0x100000041; // 'A' in its low 32 bits
    val far: u128 = 0x50000000000000000000000000000041;
    printer::println("{:c}{:c}{:c}", wide, wide - 0x200000000, far);
    printer::println("{:c}{:c}[{:>3c}]", 0x41, 0x20AC, 'z');
}
// flags: --no-std --pkg printer=tests/pkgs/printer
// expect: ���
// expect: A€[  z]
