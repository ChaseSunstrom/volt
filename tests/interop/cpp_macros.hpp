// object-like macros as a C++ header has them (cpp_macros.volt): constants of every kind, and those that
// are none, each of which must leave the rest as they are
#pragma once
#include <climits>
#include <cstdint>

#define DECK_CARDS 52 /* without the jokers */
#define DECK_NAME "dec"
#define DECK_TITLE DECK_NAME "k" "\x21\n"
#define DECK_RATIO 1.25
#define DECK_FLAGS (DECK_CARDS | 0x40)
#define DECK_ALL 0xFFFFFFFFu
#define DECK_MOST 0xFFFFFFFFFFFFFFFFull
#define DECK_LEAST LLONG_MIN
#define DECK_BELOW (-7)
#define DECK_CUT true
#define DECK_WORD sizeof(int64_t)
#define DECK_SUIT suit::SPADES
#define match 4
// not constants
#define DECK_WIDE L"wide"
#define DECK_PAIR 640, 480
#define DECK_BEGIN extern "C" {
#define DECK_END }
#define DECK_PUBLIC public:
#define DECK_TEMPLATE template <class T>
#define DECK_STATEMENT do { } while (0)
#define DECK_NOWHERE no_such_name
#define DECK_TOP (*deck_top())
#define DECK_GUARD
#define DECK_GONE 5
#undef DECK_GONE
// a function's name, and an enumerator's own
#define deck_shuffle 1
#define JOKER JOKER
// (after all of those)
#define DECK_LAST 99

enum class suit { CLUBS, SPADES = 5 };
enum { JOKER = 53 };
inline int *deck_top() { static int top = 8; return &top; }
#undef deck_shuffle
inline int deck_shuffle(int n) { return n + 1; }
#define deck_shuffle deck_shuffle
const char16_t *const deck_wide = u"wide";
DECK_BEGIN
inline int deck_count(void) { return DECK_CARDS; }
DECK_END
