// class templates with an argument past those a Volt generic takes (cpp_template_tag.volt)
#pragma once
namespace m {
template <class T, int Tag = 0> struct cell { T v; int tag() const { return Tag; } };
inline cell<int, 5> v5() { return cell<int, 5>{1}; }
inline cell<int> v0() { return cell<int>{2}; }
inline cell<int, 0> v00() { return cell<int, 0>{3}; }
inline int take(const cell<int, 5> &x) { return x.v + x.tag(); }
template <class T, int Tag = 0> struct vec { T v[2]; int tag() const { return Tag; } };
inline vec<int, 5> w5() { return vec<int, 5>{{1, 2}}; }
}
