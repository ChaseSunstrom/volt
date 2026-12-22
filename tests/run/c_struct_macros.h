/* macros that make a struct, or have statements in them (GNU C's ({ ... })): what they're given need not
   be a constant */
#include <stdlib.h>
#include <string.h>
struct pt { int x; int y; };
#define PAIR(a, b) ((struct { int x; int y; }){ a, b })
#define PT(a, b) ((struct pt){ (a), (b) })
#define FIRST(a) (((int[]){ (a), 2 })[0])
#define SUM(a) (PT(a, 1).x + PAIR(a, 2).y)
static inline int pt_area(struct pt p) { return p.x * p.y; }
#define SQUARE(a) pt_area(PT(a, a))
#define TWICE(a) ({ int t_ = (a); t_ * 2; })
#define BIGGER(a, b) ({ __typeof__(a) a_ = (a); __typeof__(b) b_ = (b); a_ > b_ ? a_ : b_; })
#define ADD_TO(p, n) ({ *(p) += (n); (void)0; })
/* a pointer to what outlives the macro */
#define LETTER(a) ({ char s_[2] = { (char)(a), 0 }; strdup(s_); })
#define KEPT(a) ({ static int k_; k_ = (a); &k_; })
/* the same with no arguments */
static int level = 5;
#define NOW ((struct pt){ level, 2 })
#define COUNTED ({ int n_ = 0; for (int i_ = 0; i_ < 4; i_++) { if (i_ == 2) continue; n_ += i_; } n_; })
#define LEVEL (*({ int *p_ = &level; p_; }))
#define NAME ({ const char *s_ = "volt"; s_ + 1; })
