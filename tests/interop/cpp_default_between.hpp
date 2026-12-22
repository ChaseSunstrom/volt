// A class template whose default argument is on neither its first declaration (a friend, with none)
// nor its definition (which doesn't repeat it), as libc++ 19 has std::vector's
#pragma once

namespace between {
template <class T> class peer {
    T v = {};
    template <class U, class A> friend class box;
};

template <class T> struct plain {
    static int size() { return (int)sizeof(T); }
};

template <class T, class A = plain<T>> class box;

template <class T, class A> class box {
    T v;

  public:
    explicit box(T x) : v(x) {}
    void add(T x) { v += x; }
    T get() const { return v; }
    int size() const { return A::size(); }
};

inline void bump(box<int> &b) { b.add(10); }
inline box<int> make(int x) { return box<int>(x); }

template <class T, int N, class A> class ring;
template <class T, int N = 3, class A = plain<T>> class ring;
template <class T, int N, class A> class ring {
  public:
    int room() const { return N * A::size(); }
};
inline int room(const ring<int> &r) { return r.room(); }
}
