#pragma once
/* packed: an enumerator's name here, and three ways to say the attribute */
enum storage { planar, packed };
struct image { enum storage how; enum storage then; };
static inline int image_size(void) { return (int)sizeof(struct image); }
static inline int image_then(const struct image *i) { return (int)i->then; }

enum __attribute__((packed)) tiny { TINY_A, TINY_B };
typedef enum { SMALL_A, SMALL_B } __attribute__((__packed__)) small_e;
#if __STDC_VERSION__ > 201710L
enum [[gnu::packed]] little { LITTLE_A, LITTLE_B };
#else
enum __attribute__((packed)) little { LITTLE_A, LITTLE_B };
#endif
struct kinds { enum tiny t; small_e s; enum little l; char last; };
static inline int kinds_size(void) { return (int)sizeof(struct kinds); }
static inline int kinds_last(const struct kinds *k) { return k->last; }
