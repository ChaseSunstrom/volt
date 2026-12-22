// calls worked out per use given an enum, or an object a pointer is wanted to (cpp_peruse_enum.volt)
#pragma once
#include <string>

enum mode { SLOW = 1, FAST };
enum class shade : unsigned char { DARK = 3, LIGHT };
struct label {
    std::string text;
};

#define MODE_CODE(m) mode_code(m)
inline int mode_code(mode m) { return m * 10; }
template <class T> auto after(T t, mode m) { return t + m; }
template <class T> auto code(T t) { return (int)t; }
template <class T> auto speed_up(T &t) {
    t = FAST;
    return (int)t;
}
template <class T> auto first(const T *t) { return (int)*t; }
template <class... A> int label_length(const label *l, A... a) { return l ? (int)l->text.size() + (int)sizeof...(a) : -1; }
template <class... A> int both(const label &l, const label *p, A... a) { return (int)(l.text.size() + p->text.size() + sizeof...(a)); }
