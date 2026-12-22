/* unnamed enums C and C++ both read (cpp_unnamed_enum.volt) */
#ifndef CPP_UNNAMED_ENUM_H
#define CPP_UNNAMED_ENUM_H
enum { LIMIT = 12, NEXT, BELOW = -3 };
enum { HIGH = 0x80000000u, LOW = 1 };
enum { WIDE = 0x100000000LL, LEAST = -9223372036854775807LL - 1 };
enum { TOP = 0xffffffffffffffffULL };
typedef enum { OFF, ON } power;
#endif
