#pragma once
/* which of its names a C type goes by */
union value { int whole; void *at; };
typedef union value __value_t;   /* the library's own name for it */
typedef __value_t value_t;
enum mode { MODE_OFF, MODE_ON };
typedef enum mode __mode_e;
typedef __mode_e mode_e;
typedef struct { int bits; } __set_t; /* one with no tag: its public typedef */
typedef __set_t set_t;
typedef struct _file __file;
struct _file { int fd; };
typedef struct _file file;

/* a struct, a union and an enum with no tag, in what only libclang types */
typedef struct { int x, y; } point_t;
typedef enum { LEVEL_LOW = 3, LEVEL_HIGH = 9 } level_t;
static const point_t origin = { 5, 6 };
static const point_t corners[2] = { { 1, 2 }, { 3, 4 } };
static level_t levels[2] = { LEVEL_LOW, LEVEL_HIGH };
#define ZERO_PT ((point_t){ 0, 9 })
#define SECOND (&corners[1])
#define EITHER(a, b) ((a).x ? (a) : (b))
