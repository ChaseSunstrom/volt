// a C++ header's object-like macros (cpp_macros.hpp): one with a constant value is a constant, as in a C
// import, and the rest are left out
use std::io;
use { "cpp_macros.hpp" } as cpp;

fn main() -> void {
    std::println("{} {} {}", cpp::DECK_CARDS, cpp::DECK_NAME, cpp::DECK_TITLE.trim());
    std::println("{} {} {} {}", cpp::DECK_RATIO, cpp::DECK_FLAGS, cpp::DECK_ALL, cpp::DECK_MOST);
    std::println("{} {} {} {}", cpp::DECK_LEAST, cpp::DECK_BELOW, cpp::DECK_CUT, cpp::DECK_WORD);
    std::println("{} {} {}", cpp::DECK_SUIT == cpp::suit::SPADES, cpp::match_, cpp::DECK_LAST);
    std::println("{} {} {}", cpp::JOKER, cpp::deck_shuffle(1), cpp::deck_count());
    // (a constant, so an array's length; and one that isn't is read by its text)
    val hand: i32[cpp::DECK_CARDS] = {};
    std::println("{} {}", hand.len, @cpp<i32>("DECK_TOP"));
}
