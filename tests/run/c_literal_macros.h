#pragma once
struct opts { int level; const char *name; };
struct pt { int x, y; };
struct cfg { const struct opts *opts; int n; };
static struct opts table[2] = { { 1, "one" }, { 2, "two" } };
static inline int opts_level(const struct opts *o) { return o->level; }
static inline struct pt swapped(const struct pt *p) { struct pt r = { p->y, p->x }; return r; }
static inline struct opts *entry(const struct pt *p) { return &table[p->x]; }
/* pointers to constant literals */
#define DEFAULT_OPTS (&(const struct opts){ .level = 7, .name = "seven" })
#define PINS ((const int[]){ 4, 5, 6 })
#define NAMES ((const char *const[]){ "x", "y" })
/* values made with one, which hold nothing of it */
#define ORIGIN ((struct pt){ 1, 2 })
#define ORIGIN_Y ((struct pt){ 1, 2 }).y
#define FIVE ((int){ 5 })
#define SWAPPED swapped(&(struct pt){ 3, 4 })
#define SWAPPED_BY(n) swapped(&(struct pt){ 3, 4 })
/* pointers to what isn't in a literal */
#define SECOND (&table[1])
#define CONFIG ((struct cfg){ &table[0], 4 })
