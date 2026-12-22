// what $CXX's own words change in a header: the C++ library it reads, a macro it defines
#pragma once
#include <string>
#include <vector>
namespace flags {
#ifdef _LIBCPP_VERSION
inline const char *library() { return "libc++"; }
inline int only_libcxx() { return 1; }
#else
inline const char *library() { return "libstdc++"; }
inline int only_libstdcxx() { return 2; }
#endif
#ifdef FROM_CXX
struct sized { int a[FROM_CXX]; };
#else
struct sized { int a[1]; };
#endif
inline std::string joined(const std::vector<int> &v) {
    std::string s;
    for (int x : v) s += std::to_string(x);
    return s;
}
}
