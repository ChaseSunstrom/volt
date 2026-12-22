/* a library's header read for a constant alone: nothing of the library is linked */
#include <stdarg.h>
#define LIB_LEVEL 4
extern int nowhere_vlog(int level, const char *format, va_list ap);
extern double _Complex nowhere_rotate(double _Complex z);
extern void nowhere_done(void);
#define nowhere_finish nowhere_done
#define NOWHERE_STATE (*nowhere_state())
extern int *nowhere_state(void);
