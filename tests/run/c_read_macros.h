/* macros that aren't constants: read each time they're used, a place, a pointer, a type, or another
   name of a function or a macro */
#include <errno.h>
#include <stdarg.h>
#include <string.h>

struct pt { int x, y; };
static struct pt hidden_origin = { 1, 2 };
static int hidden_count;

#define ORIGIN hidden_origin
#define ORIGIN_X hidden_origin.x
#define ORIGIN_AT (&hidden_origin)
#define NEXT_COUNT (++hidden_count)
#define A_PT ((struct pt){ 7, 8 })
#define LD_VALUE 1.5L
#define NOTHING ((void *)0)
#define ANY_FD ((void *)-1)
#define TICK ((void)++hidden_count)

/* types */
#define ulong_type unsigned long long
#define pt_type struct pt

/* other names: of a function, of one called through a wrapper, of a macro */
#define text_length strlen
static inline double _Complex conj_of(double _Complex z) { return __builtin_conj(z); }
#define conjugate conj_of
#define TWICE(x) ((x) * 2)
#define DOUBLED TWICE

/* a variable of no size: read as C's pointer to its first element */
extern const char volt_words[];
#define VOLT_WORDS volt_words
const char volt_words[] = "words";

/* the header's own variables */
static const int LIMIT = 8;
static const double SCALE = 2.5;
static const char TITLE[] = "title";
static const char *const NAMES[] = { "first", "second" };
static struct pt here = { 3, 4 };
static int level = 1;
