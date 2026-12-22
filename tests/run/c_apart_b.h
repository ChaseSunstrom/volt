#pragma once
/* a function called what Volt calls the accessor of c_apart_a.h's bitfield, and macros called what
   that header, c_apart_c.h and the program call variables, members, types */
static inline int flags_get_on(void) { return 55; }
#define width 80
#define height(x) 9
#define tall 3
#define length short
#define open_ 12
#define total 13
#define at 14
static int second_count = 100;
#undef COUNT
#undef PLUS
#define COUNT (second_count)
#define PLUS(x) ((x) + second_count)
/* declared again, its parameters named otherwise */
long double strtold(const char *from, char **to);
