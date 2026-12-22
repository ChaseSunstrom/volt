#pragma once
/* names that c_apart_b.h and c_apart_c.h use for something else */
struct flags { unsigned on : 1; int more; };
struct win { int width; int tall; };
typedef int length;
static int width = 44;
static inline int height(int a) { return a * 3; }
static inline int win_sum(const struct win *w) { return w->width + w->tall; }
static int first_count = 1;
#define COUNT (first_count)
#define PLUS(x) ((x) + first_count)
long double strtold(const char *text, char **end);
