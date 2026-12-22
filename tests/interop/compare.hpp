// C++20 comparisons (a <=> in the class, defaulted or not, and outside it) and hidden friends
#pragma once
#include <compare>
#include <string>
namespace cmp {
struct point { int x, y; auto operator<=>(const point &) const = default; };
struct temp { double deg; std::partial_ordering operator<=>(double o) const { return deg <=> o; } bool operator==(double o) const { return deg == o; } };
struct money { long cents; };
inline std::strong_ordering operator<=>(const money &a, const money &b) { return a.cents <=> b.cents; }
class version {
    std::string name_;
    int n_;
public:
    version(const std::string &name, int n) : name_(name), n_(n) {}
    version *operator->() { return this; }
    friend bool operator==(const version &a, const version &b) { return a.n_ == b.n_; }
    friend std::strong_ordering operator<=>(const version &a, const version &b) { return a.n_ <=> b.n_; }
    friend std::string to_text(const version &v) { return v.name_ + "-" + std::to_string(v.n_); }
    friend version operator+(const version &a, int n) { return version(a.name_, a.n_ + n); }
};
template <class T> struct cell { T v; auto operator<=>(const cell &) const = default; };
}
