/* a macro for every name runtime/prelude.h and runtime/runtime.h use for a local, a parameter, a member
   or a type of theirs, for what of the C library they call, and for names Volt gives its own C */
#pragma once
#define CLOCK_PROCESS_CPUTIME_ID 1
#define EINTR 2
#define HI 3
#define L 4
#define LO 5
#define MAX 6
#define MIN 7
#define N 8
#define O_CREAT 9
#define O_RDONLY 10
#define O_TRUNC 11
#define O_WRONLY 12
#define Q 13
#define QHI 14
#define QLO 15
#define SA_RESTART 16
#define SA_SIGINFO 17
#define SIGEV_SIGNAL 18
#define SIGPROF 19
#define SIG_IGN 20
#define T 21
#define UT 22
#define a 23
#define again 24
#define align 25
#define all 26
#define ap 27
#define argc 28
#define args 29
#define argv 30
#define at 31
#define atexit 32
#define b 33
#define back 34
#define base 35
#define big 36
#define bits 37
#define body 38
#define buf 39
#define bytes 40
#define c 41
#define cancel 42
#define cell 43
#define chars 44
#define chunk 45
#define close 46
#define count 47
#define cp 48
#define ctx 49
#define d 50
#define damage 51
#define data 52
#define desired 53
#define digits 54
#define e 55
#define end 56
#define env 57
#define err 58
#define errno 59
#define ev 60
#define every 61
#define expected 62
#define f 63
#define f32 64
#define failed 65
#define fd 66
#define fill 67
#define flags 68
#define fmt 69
#define fn 70
#define fp 71
#define frames 72
#define free 73
#define getenv 74
#define gregs 75
#define h 76
#define handle 77
#define has 78
#define have 79
#define head 80
#define hi 81
#define i 82
#define i128 83
#define i16 84
#define i32 85
#define i64 86
#define i8 87
#define in 88
#define index 89
#define is_stack 90
#define isize 91
#define itimerspec 92
#define job 93
#define k 94
#define key 95
#define l 96
#define lane 97
#define left 98
#define len 99
#define line 100
#define list 101
#define lo 102
#define loc 103
#define low 104
#define m 105
#define magic 106
#define max_digits 107
#define mh 108
#define minus 109
#define ml 110
#define mode 111
#define msg 112
#define n 113
#define name 114
#define need 115
#define neg 116
#define next 117
#define nl 118
#define now 119
#define numeric 120
#define old 121
#define one 122
#define open 123
#define out 124
#define p 125
#define pad 126
#define path 127
#define pc 128
#define per 129
#define pn 130
#define pre 131
#define pre_n 132
#define prec 133
#define prev 134
#define ptr 135
#define q 136
#define quote 137
#define quoted 138
#define r 139
#define read 140
#define regs 141
#define ret 142
#define s 143
#define sa 144
#define sa_flags 145
#define sa_mask 146
#define sa_sigaction 147
#define self 148
#define seq 149
#define si 150
#define sig 151
#define sigaction 152
#define sigemptyset 153
#define sigev_notify 154
#define sigev_signo 155
#define sigevent 156
#define signal 157
#define size 158
#define slashes 159
#define small 160
#define sp 161
#define state 162
#define strtoull 163
#define t 164
#define tag 165
#define timer_create 166
#define timer_delete 167
#define timer_settime 168
#define type 169
#define u 170
#define u128 171
#define u16 172
#define u32 173
#define u64 174
#define u8 175
#define uc 176
#define uc_mcontext 177
#define ucv 178
#define upper 179
#define usize 180
#define v 181
#define val 182
#define value 183
#define w 184
#define wait 185
#define wake_all 186
#define wake_one 187
#define what 188
#define width 189
#define word 190
#define words 191
#define write 192
#define x 193
static inline int all_names(void) {
    return CLOCK_PROCESS_CPUTIME_ID + EINTR + HI + L + LO + MAX + MIN + N + O_CREAT + O_RDONLY
        + O_TRUNC + O_WRONLY + Q + QHI + QLO + SA_RESTART + SA_SIGINFO + SIGEV_SIGNAL + SIGPROF
        + SIG_IGN + T + UT + a + again + align + all + ap + argc + args + argv + at + atexit + b
        + back + base + big + bits + body + buf + bytes + c + cancel + cell + chars + chunk
        + close + count + cp + ctx + d + damage + data + desired + digits + e + end + env + err
        + errno + ev + every + expected + f + f32 + failed + fd + fill + flags + fmt + fn + fp
        + frames + free + getenv + gregs + h + handle + has + have + head + hi + i + i128 + i16
        + i32 + i64 + i8 + in + index + is_stack + isize + itimerspec + job + k + key + l + lane
        + left + len + line + list + lo + loc + low + m + magic + max_digits + mh + minus + ml
        + mode + msg + n + name + need + neg + next + nl + now + numeric + old + one + open + out
        + p + pad + path + pc + per + pn + pre + pre_n + prec + prev + ptr + q + quote + quoted
        + r + read + regs + ret + s + sa + sa_flags + sa_mask + sa_sigaction + self + seq + si
        + sig + sigaction + sigemptyset + sigev_notify + sigev_signo + sigevent + signal + size
        + slashes + small + sp + state + strtoull + t + tag + timer_create + timer_delete
        + timer_settime + type + u + u128 + u16 + u32 + u64 + u8 + uc + uc_mcontext + ucv + upper
        + usize + v + val + value + w + wait + wake_all + wake_one + what + width + word + words
        + write + x;
}
/* what Volt makes C functions for, whose own parameters and members those are too */
struct mixed { unsigned low_bits : 3; int cells[]; };
static struct mixed *mixed_one(void) { static struct { struct mixed m_; int more_[4]; } one_; return &one_.m_; }
static inline double _Complex turned(double _Complex z_) { return z_ * 1.0i; }
#define swapped(a_, b_) ((struct { int x_; int y_; }){ b_, a_ })
