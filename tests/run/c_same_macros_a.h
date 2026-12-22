#pragma once
/* c_same_macros_b.h gives these names other bodies: each header's are its own */
struct first_state { int v; };
static struct first_state first_state = { 111 };
static inline int *first_at(int n) { static int all[3] = { 10, 20, 30 }; return &all[n]; }
#define CURRENT (first_state.v)
#define STREAM (first_at(1))
#define SCALED(x) ((x) * 2)
#define REAL float
static int first_var = 1;
#define CHOSEN first_var
/* members named by Volt words, which Volt calls in_ and match_ */
struct span_of { int in; int match; };
static inline int span_total(const struct span_of *s) { return s->in * 10 + s->match; }
