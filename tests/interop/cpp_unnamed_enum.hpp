// unnamed enums: C's way to name integer constants (cpp_unnamed_enum.volt). The part C can read too is
// cpp_unnamed_enum.h
#pragma once
#include "cpp_unnamed_enum.h"

namespace net {
enum { PORT = 8080, MASK = PORT & 0xff };
inline namespace v1 { enum { REVISION = 3 }; }
namespace deep { enum : unsigned char { TTL = 64, MAX_TTL = 255 }; }
}
extern "C" { enum { LINKED = 21 }; }

struct ring {
    enum { N = 4, LAST = N - 1 };
    int at[N];
    static int size() { return N; }
};
inline ring make_ring() { ring r = {{1, 2, 3, 4}}; return r; }
namespace geo {
class grid { // (held by handle)
    enum { SECRET = 1 };
    int cells[2];
public:
    enum : long long { ROWS = 2, FAR = 1LL << 40 };
    enum { on = 1, off } state;
    struct cell { enum { SIZE = 16 }; int v; };
    grid() : state(off) { cells[0] = 5; cells[1] = 6; }
    int cell_at(int i) const { return cells[i]; }
};
}
// one named to C++, by its typedef or as it is, is still a Volt enum
typedef enum { RED, GREEN = 4 } color;
inline color next(color c) { return c == RED ? GREEN : RED; }
// names something else has: a struct's, a macro's, and two that are one in Volt
struct tally { int size; };
enum { tally = 5, val, val_ };
enum { twice = 2, thrice };
#define twice(x) ((x) * 2)
