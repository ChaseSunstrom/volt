/* types as real headers write them: chains of reserved typedefs, arrays as parameters, an attribute
   that sets the size, a packed enum and one with a type, lengths only the compiler works out */
#include <signal.h>
#include <stddef.h>
#include <wchar.h>

typedef struct { unsigned long bits[2]; } __set;
typedef __set set_type;
typedef int wide_int __attribute__((__mode__(__DI__)));
typedef unsigned char id_type[16];
enum small { S_ONE = 1, S_TWO } __attribute__((packed));
struct with_lengths {
    char name[15 * sizeof(int) - 4];
    __typeof__(sizeof(int)) n;
    enum small s;
};

static inline int sum_all(int n, int xs[n]) {
    int s = 0;
    for (int i = 0; i < n; i++) s += xs[i];
    return s;
}
static inline int first_of(const int xs[restrict static 1]) { return xs[0]; }
static inline void fill_id(id_type id, int with) { for (int i = 0; i < 16; i++) id[i] = with + i; }
static inline unsigned long set_word(const set_type *s, int i) { return s->bits[i]; }

typedef int op_fn(int, int);
static inline int run_op(op_fn *f, int a, int b) { return f(a, b); }
