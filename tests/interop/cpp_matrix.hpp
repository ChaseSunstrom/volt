// A fixed-size matrix (as Eigen's): data() and size() but no empty(), so not a container; and a
// container of the library's own beside it
#pragma once
#include <vector>

namespace mx {
template <class T, int R, int C> class matrix {
    T v_[R * C];

  public:
    matrix() {
        for (int i = 0; i < R * C; i++) v_[i] = T(i);
    }
    // (as Eigen's: these take anything, so asking what it can be made from says nothing)
    template <class A, class B> matrix(const A &a, const B &b) : matrix() { v_[0] = T(a) + T(b); }
    T *data() { return v_; }
    const T *data() const { return v_; }
    int size() const { return R * C; }
    int rows() const { return R; }
    int cols() const { return C; }
    T get(int r, int c) const { return v_[r * C + c]; }
    matrix<T, C, R> transposed() const {
        matrix<T, C, R> t;
        for (int r = 0; r < R; r++)
            for (int c = 0; c < C; c++) t.data()[c * R + r] = get(r, c);
        return t;
    }
};
typedef matrix<double, 2, 3> m23;
inline m23 ramp() { return m23(); }
inline double corner(const m23 &m) { return m.get(1, 2); }

template <class T> class list {
    std::vector<T> v_;

  public:
    list() {}
    list(const T *from, const T *to) : v_(from, to) {}
    T *data() { return v_.data(); }
    const T *data() const { return v_.data(); }
    std::size_t size() const { return v_.size(); }
    bool empty() const { return v_.empty(); }
};
inline list<int> upto(int n) {
    std::vector<int> v;
    for (int i = 1; i <= n; i++) v.push_back(i);
    return list<int>(v.data(), v.data() + v.size());
}
}
