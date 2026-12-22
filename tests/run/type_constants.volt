// expect: 4 8 4 10
// expect: 1 7 true
// expect: 9 2
// a val in a namespace named as the type beside it is written type::NAME: in full, from the type's own
// namespace, in an array's length and another constant; the type's variants and fns come first
use std::io;

namespace lib {
    struct ring {
        at: u8[ring::SIZE];
    }

    attach fn make(static this: ring) -> ring {
        return { at: { 1, 2, 3, 4 } };
    }

    attach fn sum(this: ring&) -> i32 {
        var n: i32 = 0;
        for (i) in 0..ring::SIZE {
            n += this.at[i];
        }
        return n;
    }

    namespace ring {
        val SIZE: i32 = 4;
    }

    enum mode: i32 {
        ON = 1,
    }

    namespace mode {
        val ON: i32 = 5;
        val MASK: i32 = 7;
    }

    <T>
    struct cell {
        v: T;
    }

    namespace cell {
        val LIMIT: i32 = 9;
    }

    namespace deep {
        struct leaf {
            n: i32;
        }

        namespace leaf {
            val DEPTH: i32 = 2;
        }
    }
}

val TWICE: i32 = lib::ring::SIZE * 2;

fn main() -> void {
    val r = lib::ring::make();
    var buf: u8[lib::ring::SIZE];
    std::println("{} {} {} {}", lib::ring::SIZE, TWICE, buf.len, r.sum());
    val m = lib::mode::ON;
    std::println("{} {} {}", @cast<i32>(m), lib::mode::MASK, m == lib::mode::ON);
    std::println("{} {}", lib::cell::LIMIT, lib::deep::leaf::DEPTH);
}
