// functions with C's ... (cpp_variadic.volt)
#pragma once
#include <stdarg.h>
#include <stdio.h>
#include <string>

inline int say(char *out, size_t n, const char *f, ...) {
    va_list ap;
    va_start(ap, f);
    int r = vsnprintf(out, n, f, ap);
    va_end(ap);
    return r;
}
struct mark { int a; int b; };
inline int marks(int n, ...) {
    va_list ap;
    int sum = 0;
    va_start(ap, n);
    for (int i = 0; i < n; i++) {
        mark m = va_arg(ap, mark);
        sum += m.a * m.b;
    }
    va_end(ap);
    return sum;
}
inline int fill(int n, ...) {
    va_list ap;
    va_start(ap, n);
    for (int i = 0; i < n; i++) {
        *va_arg(ap, int *) = i + 1;
    }
    va_end(ap);
    return n;
}
// overloads: the format first, or a level before it
struct journal {
    std::string last;
    int note(const char *f, ...) {
        char b[200];
        va_list ap;
        va_start(ap, f);
        int r = vsnprintf(b, sizeof b, f, ap);
        va_end(ap);
        last = b;
        return r;
    }
    int note(int level, const char *f, ...) {
        char b[200];
        va_list ap;
        va_start(ap, f);
        int r = vsnprintf(b, sizeof b, f, ap);
        va_end(ap);
        last = std::string((size_t)level, '!') + b;
        return r;
    }
    static int first(int n, ...) {
        va_list ap;
        va_start(ap, n);
        int r = va_arg(ap, int);
        va_end(ap);
        return n + r;
    }
};
inline int strict(int n, ...) {
    if (n < 0) {
        throw std::string("negative");
    }
    return n;
}

// curl_easy_setopt's shape: an object, an enum saying what comes next, and a macro of the same name
enum setting { DEPTH = 1, TITLE };
inline int journal_set(journal *j, setting s, ...) {
    if (!j) {
        return -1;
    }
    va_list ap;
    va_start(ap, s);
    int r;
    if (s == DEPTH) {
        r = va_arg(ap, int);
    } else {
        j->last = va_arg(ap, const char *);
        r = (int)j->last.size();
    }
    va_end(ap);
    return r;
}
#define journal_set(j, s, v) journal_set(j, s, v)
// an object's address after the parameters
inline int lengths(int n, ...) {
    va_list ap;
    int sum = 0;
    va_start(ap, n);
    for (int i = 0; i < n; i++) {
        sum += (int)va_arg(ap, journal *)->last.size();
    }
    va_end(ap);
    return sum;
}
// C++ takes the one without the ... where both take a call
inline int either(const std::string &s, int n) { return (int)s.size() * 100 + n; }
inline int either(const char *, ...) { return -1; }
