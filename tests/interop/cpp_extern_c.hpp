// extern "C" where C++ writes it: around a C library's header, on one declaration, in a namespace, and
// inside another (cpp_extern_c.volt)
#pragma once
#include "cpp_extern_c.h"

extern "C" int pan_single(int x);
extern "C" inline int pan_single(int x) { return x * 3; }

extern "C" {
extern "C++" {
namespace back {
struct plate { int z; };
inline plate make(int z) {
    plate p = { z };
    return p;
}
}
}
// a C function's C++ overload
inline int pan_over(int x) { return x; }
}
inline int pan_over(double x) { return (int)x + 1000; }

namespace grill {
extern "C" {
struct bar { float x, y; };
typedef struct bar bar_t;
enum side { SIDE_A, SIDE_B };
enum { SIDES = 2 };
inline float grill_dot(struct bar a, struct bar b) { return a.x * b.x + a.y * b.y; }
extern "C" {
inline int grill_side(enum side s) { return s + 40; }
}
}
extern "C" inline struct bar grill_unit(void) {
    struct bar b = { 1, 0 };
    return b;
}
inline bar twice(bar b) {
    b.x *= 2;
    b.y *= 2;
    return b;
}
// the same struct outside a block, to compare
struct bare { float x, y; };
inline bare thrice(bare b) {
    b.x *= 3;
    b.y *= 3;
    return b;
}
}
