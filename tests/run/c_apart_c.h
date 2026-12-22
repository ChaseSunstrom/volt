#pragma once
/* c_apart_a.h was read already: its macros here are still its own */
#include "c_apart_a.h"
/* and c_apart_b.h's macros aren't this header's */
struct box { int width; int height; };
static inline int box_area(const struct box *b, int tall) { int width = b->width; return width * b->height * tall; }
