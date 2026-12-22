// functions of one name whose Volt signatures would look the same: a member and a free swap, two
// classes' statics, and an overload with a parameter Volt has no form for (worked out per use)
#pragma once
struct slot { int n; void swap(slot &o) { int t = n; n = o.n; o.n = t; } };
inline void swap(slot &a, slot &b) { a.swap(b); }
struct fast { int q; static int step() { return 1; } static constexpr bool steady = true; };
struct slow { int q; static int step() { return 2; } static constexpr bool steady = false; };
struct gauge {
    int v;
    void bump() { v += 1; }
    void bump(int (&by)[2]) { v += by[0] + by[1]; }
    template <class T, class U> void bump(T, U) { v += 100; }
};
