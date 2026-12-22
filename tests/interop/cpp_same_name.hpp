// a struct, class, union or enum and something else of its name, as C headers have them (struct stat and
// stat()): C++ takes the plain name for the other one (cpp_same_name.volt)
#pragma once
#include <string>
#include <vector>

struct ledger {
    int a;
    int twice() const { return a * 2; }
};
inline int ledger(int x) { return x + 100; }
// (the function first)
int grade(void);
enum grade { GRADE_A, GRADE_B = 4 };
inline int grade(void) { return 7; }
union slab { int i; float f; };
inline int slab(int x) { return x + 200; }
inline union slab make_slab(int x) {
    union slab s;
    s.i = x;
    return s;
}
// a variable, a constant and a macro
struct gauge { int q; };
static struct gauge gauge = { 9 };
struct quota { int q; };
const int quota = 11;
struct bumped { int m; };
#define bumped(x) ((x) + 1)
// a class C++ holds
struct parcel {
    std::string s;
    parcel(const char *p) : s(p) {}
    int len() const { return (int)s.size(); }
    static int count() { return 3; }
};
inline int parcel(const struct parcel &p) { return p.len(); }
inline struct parcel wrap(int n) { return (struct parcel)(n ? "abc" : ""); }
inline struct parcel *shared_parcel() {
    static struct parcel p("static");
    return &p;
}
namespace depot {
struct ledger { double d; };
inline double ledger(double d) { return d / 2; }
inline double doubled(struct ledger l) { return l.d * 2; }
}
// a field of its type's own name
struct shelf {
    struct slot { int x; } slot;
    enum mode { OPEN, SHUT } mode;
    int n;
};

inline int all_of(struct ledger l, enum grade g, union slab s, struct gauge v, struct parcel &p) { return l.a + g + s.i + v.q + p.len(); }
inline int shelf_sum(shelf s) { return s.slot.x + s.n + s.mode; }
inline int slot_x(struct shelf::slot s) { return s.x; }
inline std::vector<struct ledger> ledgers(int n) {
    std::vector<struct ledger> v;
    for (int i = 0; i < n; i++) {
        struct ledger l = { i };
        v.push_back(l);
    }
    return v;
}
inline int total(const std::vector<struct ledger> &v) {
    int n = 0;
    for (size_t i = 0; i < v.size(); i++) {
        n += v[i].a;
    }
    return n;
}
inline int pick(struct ledger l) { return l.a; }
inline int pick(struct gauge g) { return g.q; }
template <class T> T same(T t) { return t; }
// a name of C's library, which this header doesn't include and the program's C++ has all the same
struct random { int seed; };
inline struct random seeded(int s) {
    struct random r = { s };
    return r;
}
struct keeper {
    struct ledger l;
    struct parcel p;
    keeper() : l(), p("kept") {}
    struct ledger get() { return l; }
    virtual int go(struct ledger x) { return x.a; }
    virtual ~keeper() {}
};
