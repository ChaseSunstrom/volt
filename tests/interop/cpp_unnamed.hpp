// members with no type name of their own (cpp_unnamed.volt)
#pragma once
struct Event {
    int type;
    struct { int x, y; } pos;
    struct { int k; } keys[2];
};
inline int event_x(const Event &e) { return e.pos.x + e.keys[1].k; }
inline Event make_event() { Event e{}; e.type = 1; e.pos.x = 4; e.keys[1].k = 30; return e; }
class Mode {
    enum { small = 4, large = 8 };
    enum { on, off } state;
public:
    Mode() : state(off) {}
    int size() const { return state == on ? small : large; }
};
union Number {
    enum { whole, real };
    int i;
    float f;
};
inline int number(const Number &n) { return n.i; }
enum { LIMIT = 12 };
inline int limit() { return LIMIT; }
namespace { struct Hidden { int v; }; }
inline int hidden() { return Hidden{5}.v; }
