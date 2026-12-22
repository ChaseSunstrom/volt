/* what cpp_extern_c.h declares, compiled as C */
#include "cpp_extern_c.h"
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>

struct pan_oven { int degrees; };
int pan_counter = 3;
const int pan_limit = 40;
struct pan_spot pan_origin = { 7, 8 };

int pan_add(int a, int b) { return a + b; }
int pan_sum(struct pan_spot p) { return p.x + p.y; }
struct pan_spot pan_move(struct pan_spot p, int by) {
    p.x += by;
    p.y += by;
    return p;
}
struct pan_tiny pan_flip(struct pan_tiny t) {
    struct pan_tiny r;
    r.c = (signed char)t.s;
    r.s = t.c;
    return r;
}
struct pan_wide pan_grow(struct pan_wide w) {
    for (int i = 0; i < 4; i++) {
        w.d[i] *= 2;
    }
    w.n++;
    return w;
}
struct pan_mixed pan_mix(float f, long long l, char mark) {
    struct pan_mixed m;
    m.f = f;
    m.l = l;
    m.mark = mark;
    return m;
}
pan_size pan_scale(pan_size s, int k) {
    s.w *= k;
    s.h *= k;
    return s;
}
enum pan_heat pan_hotter(enum pan_heat h) { return h == PAN_OFF ? PAN_LOW : PAN_HIGH; }
pan_way pan_way_of(int n) { return n < 0 ? PAN_DOWN : PAN_UP; }
int pan_apply(pan_step f, int x, void *user) { return f(x, user); }
int pan_total(const struct pan_link *l) {
    int n = 0;
    for (; l; l = l->next) {
        n += l->v;
    }
    return n;
}
int pan_length(const char *s) { return (int)strlen(s); }
int pan_each(int n, ...) {
    va_list ap;
    int sum = 0;
    va_start(ap, n);
    for (int i = 0; i < n; i++) {
        sum += va_arg(ap, int);
    }
    va_end(ap);
    return sum;
}
pan_oven *pan_oven_new(int degrees) {
    pan_oven *o = malloc(sizeof *o);
    o->degrees = degrees;
    return o;
}
int pan_oven_heat(const pan_oven *o) { return o->degrees; }
void pan_oven_free(pan_oven *o) { free(o); }
int pan_tally(const char *what, struct pan_tally *out) {
    out->count = (int)strlen(what);
    return 0;
}
