/* a signal set with nothing in it, whatever the system makes sigset_t (a struct, macOS's __uint32_t) */
#include <signal.h>

static inline sigset_t no_signals(void) { sigset_t s; sigemptyset(&s); return s; }
