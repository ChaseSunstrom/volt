#pragma once
/* c_apart_a.h was read already: its macros here are still its own */
#include "c_apart_a.h"
/* and c_apart_b.h's macros aren't this header's */
struct box { int width; int height; };
static inline int box_area(const struct box *b, int tall) { int width = b->width; return width * b->height * tall; }
struct door { unsigned open_ : 2; };
static inline int door_sum(const struct door *d, int n) {
    int total = 0;
    for (int at = 0; at < n; at++) total += d->open_;
    return total;
}
#define both(a_, b_) ((struct { int open_; int total; }){ a_, b_ })
