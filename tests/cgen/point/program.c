// program.c: the whole program as one C unit: cc program.c builds it. voltc passes
// -fwrapv -fno-strict-aliasing -ffp-contract=off, which this C counts on when it's optimized
#include "prelude.h"
#include "runtime.c"
#include "volt.h"
#include "point.c"
