/* C names that are Volt words */
struct match { int in; struct { int use; } fn; };
enum loop { val = 3, var = 4 };
typedef int trait;
#define error 42
static inline int move(int this, int match) { return this * match; }
static inline int copy(struct match *as) { return as->in + as->fn.use; }
struct error_bits { unsigned namespace : 3; unsigned catch : 5; };
