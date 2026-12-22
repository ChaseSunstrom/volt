/* names C has and Volt can't: each says why */
#include <complex.h>
#define BROKEN (not_there + 1)
#define A_STATEMENT do { } while (0)
#define A_FLAG
#define TOO_WIDE (1.0L + 2.0iL)
#define A_MACRO_CALL(x) ((x) * 2)
struct parts { unsigned low : 4; long double wide; int n; int rest[]; };
