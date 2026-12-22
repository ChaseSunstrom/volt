/* a C library's header, as C and C++ both read it (cpp_extern_c.volt): what's in its extern "C" block */
#ifndef CPP_EXTERN_C_H
#define CPP_EXTERN_C_H
#include <stddef.h>
#ifdef __cplusplus
extern "C" {
#endif
struct pan_spot { int x; int y; };
typedef struct pan_spot pan_spot_t;
struct pan_tiny { signed char c; short s; };
struct pan_wide { double d[4]; int n; };
struct pan_mixed { float f; long long l; char mark; };
typedef struct { int w; int h; } pan_size;
enum pan_heat { PAN_OFF, PAN_LOW = 5, PAN_HIGH };
typedef enum { PAN_DOWN = -1, PAN_UP = 1 } pan_way;
enum { PAN_MAX = 12, PAN_FLAG = 1 << 4 };
typedef struct pan_oven pan_oven; /* only declared here */
typedef int (*pan_step)(int, void *);
struct pan_link { int v; struct pan_link *next; };

int pan_add(int a, int b);
int pan_sum(struct pan_spot p);
struct pan_spot pan_move(struct pan_spot p, int by);
struct pan_tiny pan_flip(struct pan_tiny t);
struct pan_wide pan_grow(struct pan_wide w);
struct pan_mixed pan_mix(float f, long long l, char mark);
pan_size pan_scale(pan_size s, int k);
enum pan_heat pan_hotter(enum pan_heat h);
pan_way pan_way_of(int n);
int pan_apply(pan_step f, int x, void *user);
int pan_total(const struct pan_link *l);
int pan_length(const char *s);
int pan_each(int n, ...);
pan_oven *pan_oven_new(int degrees);
int pan_oven_heat(const pan_oven *o);
void pan_oven_free(pan_oven *o);

/* a struct and a function of one name */
struct pan_tally { int count; };
int pan_tally(const char *what, struct pan_tally *out);

extern int pan_counter;
extern const int pan_limit;
extern struct pan_spot pan_origin;

#define PAN_ADD3(a, b, c) pan_add(pan_add(a, b), c)
#define PAN_PAST(n) (PAN_MAX + (n))
#ifdef __cplusplus
}
#endif
#endif
