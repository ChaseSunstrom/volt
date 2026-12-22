// an assembly with members Volt can't take: see Odd.cs
// expect: true 18446744073709551615 9223372036854775808
// expect: true 0 1 2
// expect: 5 6 1 3
use std::io;
use dotnet { "Odd.cs" } as odd;

fn main() -> void {
    val top = odd::Calls::Same(odd::Wide::Top);
    std::println("{} {} {}", top == odd::Wide::Top, odd::Calls::Number(top), odd::Calls::Number(odd::Wide::Mid));
    std::print("{} ", odd::Calls::Allow(odd::Perm::Read) == odd::Perm::Both);
    std::println("{} {} {}", odd::Calls::Word(odd::Words::match_), odd::Calls::Word(odd::Words::match__), odd::Calls::Word(odd::Words::Other));
    val m = odd::match_::new();
    std::println("{} {} {} {}", odd::Members::new().Good(), m.type_(), m.error_(), m.copy_(5, 2));
}
