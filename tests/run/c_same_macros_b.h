#pragma once
struct second_state { double v; };
static struct second_state second_state = { 2.5 };
static inline int *second_at(int n) { static int all[3] = { 40, 50, 60 }; return &all[n]; }
#undef CURRENT
#undef STREAM
#undef SCALED
#undef REAL
#undef CHOSEN
#define CURRENT (second_state.v)
#define STREAM (second_at(2))
#define SCALED(x) ((x) + 1000)
#define REAL double
static int second_var = 2;
#define CHOSEN second_var
/* names that end in _ themselves */
static inline int match_(int a) { return a + 1; }
struct has_in_ { int in_; };
static inline int in_of(const struct has_in_ *h) { return h->in_; }
