// enumerators that repeat a value (cpp_enum_again.volt): fmt's type, any enum with a first, a last or
// a default
#pragma once
namespace again {
enum class color { none, red, green, blue, first = red, last = blue, after };
enum plain { LOW = 1, HIGH = 5, USUAL = LOW };
struct lamp {
    enum mode { OFF, ON, START = ON };
    color c = color::first;
    mode m = START;
};
// (a name the alias of size's last would take)
enum class size { small, large, last = large };
inline int size_last() { return 7; }

inline color next(color c) { return c == color::last ? color::first : static_cast<color>(static_cast<int>(c) + 1); }
inline int count() { return static_cast<int>(color::last); }
inline plain usual() { return USUAL; }
}
