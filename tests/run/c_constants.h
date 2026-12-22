/* macros and enumerators as constants: each its C value, of its C type */
#include <limits.h>
#include <math.h>
#include <stdint.h>

/* a literal's type: a decimal one that doesn't fit an int is a long, a hex one an unsigned first */
#define DEC_BIG 4294967295
#define HEX_BIG 0xffffffff
#define HEX_TOP 0x80000000
#define SHIFTED (1 << 31)
/* characters: escapes, a negative char, several in one */
#define BELL '\a'
#define NUL_CHAR '\0'
#define HIGH_CHAR '\xff'
#define TWO_CHARS 'ab'
/* (-1, or 255 where char is unsigned: arm64 Linux) */
static inline int high_char(void) { return HIGH_CHAR; }
/* casts, to types and to typedefs */
typedef uint8_t byte_t;
#define CUT ((unsigned char)300)
#define CUT_TYPEDEF ((byte_t)257)
#define TRUNCATED ((int)3.7)
#define MINUS_ONE_UL ((unsigned long long)-1)
#define NEGATIVE_BYTE ((signed char)200)
#define THIRD (1 / 3.0f)
/* C's arithmetic: an int beside an unsigned is unsigned */
#define WRAPS (-1 < 0U)
#define ALL_BITS (~0U)
#define PICKED (sizeof(long long) == 8 ? 'y' : 'n')
#define SIZED (sizeof(int) + sizeof(double))
#define IS_SET ((_Bool)4)
/* another macro's call, which only the compiler works out */
#define JOIN4(a, b, c, d) ((uint32_t)(a) | ((uint32_t)(b) << 8) | ((uint32_t)(c) << 16) | ((uint32_t)(d) << 24))
#define FOURCC JOIN4('N', 'V', '1', '2')

/* enumerators after one the parser can't work out by itself */
struct rec { int a; double b; };
enum kinds { K_SIZE = sizeof(struct rec), K_NEXT, K_CODE = JOIN4(1, 0, 0, 0), K_LAST };
