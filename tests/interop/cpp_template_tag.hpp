// class templates with an argument past those a Volt generic takes, or of a type Volt gives C++ back
// as another (cpp_template_tag.volt)
#pragma once
namespace m {
template <class T, int Tag = 0> struct cell { T v; int tag() const { return Tag; } };
inline cell<int, 5> v5() { return cell<int, 5>{1}; }
inline cell<int> v0() { return cell<int>{2}; }
inline cell<int, 0> v00() { return cell<int, 0>{3}; }
inline int take(const cell<int, 5> &x) { return x.v + x.tag(); }
template <class T, int Tag = 0> struct vec { T v[2]; int tag() const { return Tag; } };
inline vec<int, 5> w5() { return vec<int, 5>{{1, 2}}; }
// (Volt's i8 is C++'s signed char; i64 is int64_t, one of long and long long)
template <class T> struct box { T a; int n; };
inline box<char> chars() { box<char> x = {'a', 1}; return x; }
inline int take_chars(const box<char> &x) { return x.a + x.n; }
inline box<long> longs() { box<long> x = {4, 1}; return x; }
inline int take_longs(const box<long> &x) { return (int)x.a + x.n; }
inline box<long long> wide() { box<long long> x = {5, 1}; return x; }
inline int take_wide(const box<long long> &x) { return (int)x.a + x.n; }
inline box<box<char> > nested() { box<box<char> > x = {chars(), 2}; return x; }
inline int take_nested(const box<box<char> > &x) { return x.a.a + x.n; }
inline int take_ints(const box<int> &x) { return x.a + x.n; }
// a class with one as a field is still a Volt struct
struct holds { box<char> b; int k; };
inline holds make_holds() { holds h = {{'b', 3}, 7}; return h; }
inline int take_holds(const holds &h) { return h.b.a + h.b.n + h.k; }
}
