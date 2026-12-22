// class templates whose fields aren't all there is to their layout, each with functions saying what
// C++ has in the fields (cpp_template_layout.volt)
#pragma once
namespace lay {
// bit-fields share a word
template <class T> struct flags { T v; unsigned a : 3; unsigned b : 5; int w; };
inline flags<int> make_flags() { flags<int> x{}; x.v = 9; x.a = 5; x.b = 17; x.w = 4; return x; }
inline int flags_v(const flags<int> &x) { return x.v; }
inline int flags_a(const flags<int> &x) { return x.a; }
inline int flags_b(const flags<int> &x) { return x.b; }
inline int flags_w(const flags<int> &x) { return x.w; }
template <class T> struct few { T d[4]; unsigned count : 4; unsigned kind : 4; int tail; };
inline few<int> make_few() { few<int> x{}; x.d[2] = 9; x.count = 3; x.kind = 6; x.tail = 42; return x; }
inline int few_count(const few<int> &x) { return x.count; }
inline int few_tail(const few<int> &x) { return x.tail; }
// an anonymous union's or struct's members are the class's, over or beside the others
template <class T> struct either { int tag; union { T i; float f; }; int w; };
inline either<int> make_either() { either<int> x{}; x.tag = 1; x.i = 2; x.w = 3; return x; }
inline int either_i(const either<int> &x) { return x.i; }
inline int either_w(const either<int> &x) { return x.w; }
template <class T> struct mat { union { T m[4]; struct { T a, b, c, d; }; }; int k; };
inline mat<float> make_mat() { mat<float> x{}; x.m[1] = 9; x.k = 5; return x; }
inline float mat_b(const mat<float> &x) { return x.b; }
inline int mat_k(const mat<float> &x) { return x.k; }
// a member of an unnamed struct, which has no Volt type
template <class T> struct at { int tag; struct { T x, y; } p; int w; };
inline at<int> make_at() { at<int> x{}; x.tag = 1; x.p.x = 2; x.w = 3; return x; }
inline int at_w(const at<int> &x) { return x.w; }
// a member that takes no room of its own
struct none {};
template <class T> struct shared { [[no_unique_address]] none a; T v; };
inline shared<int> make_shared() { shared<int> x{}; x.v = 7; return x; }
inline int shared_v(const shared<int> &x) { return x.v; }
// a virtual method or destructor puts a pointer before the fields
template <class T> struct node { T d; T e; virtual ~node() {} };
inline node<int> make_node() { node<int> x; x.d = 1; x.e = 8; return x; }
inline int node_d(const node<int> &x) { return x.d; }
inline int node_e(const node<int> &x) { return x.e; }
// a reference
template <class T> struct ref { T &r; int n; };
inline ref<int> make_ref() { static int k = 6; ref<int> x = {k, 2}; return x; }
inline int ref_r(const ref<int> &x) { return x.r; }
inline int ref_n(const ref<int> &x) { return x.n; }
// and those Volt lays out: pointers and arrays, padding, a member of an empty class
template <class T> struct ptrs { T *p; const T *q[2]; int n; };
inline ptrs<int> make_ptrs() { static int k[2] = {4, 5}; ptrs<int> x = {k, {k, k + 1}, 6}; return x; }
inline int ptrs_q1(const ptrs<int> &x) { return *x.q[1]; }
inline int ptrs_n(const ptrs<int> &x) { return x.n; }
template <class T> struct plain { char c; T v; short s[3]; none e; int n; };
inline plain<double> make_plain() { plain<double> x{}; x.c = 'p'; x.v = 1.5; x.s[2] = 6; x.n = 12; return x; }
inline double plain_v(const plain<double> &x) { return x.v; }
inline int plain_s2(const plain<double> &x) { return x.s[2]; }
inline int plain_n(const plain<double> &x) { return x.n; }
}
