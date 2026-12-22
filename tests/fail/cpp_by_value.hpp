// A class that can't be copied or moved, and functions taking anything
#pragma once
class lock {
    int *n_;

  public:
    explicit lock(int n) : n_(new int(n)) {}
    ~lock() { delete n_; }
    lock(const lock &) = delete;
    lock &operator=(const lock &) = delete;
    int n() const { return *n_; }
};
struct reader {
    template <class... A> static int sum(const A &...a) { return (a.n() + ...); }
};
