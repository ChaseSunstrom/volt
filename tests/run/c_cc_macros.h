#pragma once
/* macros that ask which compiler this is, and what C makes of them */
#define LIB_GCC_AT_LEAST(major) (__GNUC__ >= (major))
#define LIB_HAS_NEW LIB_GCC_AT_LEAST(5)
static inline int c_has_new(void) { return LIB_HAS_NEW; }
#ifdef __clang__
#define WHO(x) ((x) + 1)
#define NOTE "clang"
#else
#define WHO(x) ((x) + 2)
#define NOTE "another"
#endif
#define WHO_AM_I ((int)WHO(100L))
static inline int c_who(void) { return WHO_AM_I; }
static inline int c_who_with(int x) { return WHO(x); }
static inline int c_note(int i) { return NOTE[i]; }
#define NOTED ((int)(NOTE "!")[0])
/* gcc's own way to write a float, which clang can't read */
#if defined(__GNUC__) && !defined(__clang__) && __GNUC__ >= 7
#define THIRD ((float)1.5f32)
#else
#define THIRD ((float)1.5f)
#endif
/* const numbers, all of a line's */
#define LIMIT_OF(x) ((x) * 2)
static const int LIMIT = LIB_HAS_NEW ? 8 : 6, AFTER = LIMIT_OF(7), LAST = 9;
static const unsigned char SMALL = 300 & 255;
static inline int c_limit(void) { return LIMIT; }
