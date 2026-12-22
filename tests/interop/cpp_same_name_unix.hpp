// the pair every Unix has (cpp_same_name_unix.volt)
#pragma once
#include <sys/stat.h>
inline struct stat stat_sized(long n) {
    struct stat s = {};
    s.st_size = n;
    return s;
}
inline long stat_size(const struct stat &s) { return (long)s.st_size; }
