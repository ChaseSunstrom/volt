// Classes and class templates with array members: of numbers, text, enums, pointers, classes, arrays
#pragma once
#include <string>

namespace arr {
enum class color : unsigned char { RED, GREEN, BLUE };
struct cell { int v; char tag; };

struct mixed {
    char name[8];
    float m[3];
    double grid[2][3];
    color c[3];
    cell cells[2];
    const int *at[2];
    int n;
};
inline double total(const mixed &x) {
    double s = x.m[0] + x.m[1] + x.m[2] + x.n + x.cells[1].v;
    for (auto &row : x.grid)
        for (double d : row) s += d;
    return s;
}
inline mixed make() {
    static const int five = 5;
    mixed x{"abc", {1.5f, 2.0f, 3.0f}, {{1, 2, 3}, {4, 5, 60}}, {color::BLUE, color::RED, color::GREEN}, {{7, 'x'}, {8, 'y'}}, {nullptr, &five}, 9};
    return x;
}
inline mixed grow(mixed x) {
    x.m[2] += 1;
    x.grid[1][2] *= 2;
    return x;
}

// a class template's
template <class T> struct trio {
    T v[3];
    char tag[4];
    T sum() const { return v[0] + v[1] + v[2]; }
};
inline trio<int> three() { return {{1, 2, 3}, "ab"}; }

// held by handle for another reason: the array has no accessor, C++ text reads it
struct named {
    std::string name = "n";
    int xs[2] = {4, 6};
};
}
