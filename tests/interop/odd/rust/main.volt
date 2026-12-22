// a crate with members Volt can't take: see odd/src/lib.rs
// expect: 3 1 2 b
// expect: 4 5 shared 6
// expect: 7 paired 8 maybe 9
// expect: 10 11 true false
// expect: ERROR(not a number) label
// expect: 12 6
// expect: volt 1 9
// expect: 13 1
// expect: 2031
// expect: true 17 15 row 2
// expect: true 36 true
// expect: kept
// expect: 0 1 2 true 3
// expect: 6 8 9 10
// expect: 11 Code(12) Other(thirteen)
// expect: 1 0 ERROR(nothing left) 14 15
use std::io;
use std::string;
use { "odd" } as odd;

struct pawn {
    at: i32 = 0;
}

attach odd::Piece -> pawn {
    fn move_(this, by: i32) -> i32 {
        return this.at + by * 10;
    }
}

fn main() -> !void {
    var b = odd::bag();
    val raw = b.raw() ?? return;
    val words = b.words() ?? return;
    std::println("{} {} {} {}", raw.len, raw[0], words.len, words[1]);
    val near = b.near() ?? return;
    std::println("{} {} {} {}", b.spot().x, near.x, b.shared().text(), b.shared().id());
    val (n, tag) = b.pair();
    val (word, m) = b.maybe() ?? return;
    std::println("{} {} {} {} {}", n, tag.text(), tag.id(), word, m);
    val counts = b.counts() ?? return;
    val spots = b.spots();
    val here = spots.get(std::string::from("here")) ?? return;
    val ten = counts.get(std::string::from("ten")) ?? return;
    val kinds = b.kinds();
    std::println("{} {} {} {}", *ten, here.x, kinds.contains(odd::Kind::Small), kinds.contains(odd::Kind::Big));
    val parsed = b.parsed();
    if (parsed.err) {
        std::println("{} {}", parsed.err, b.label());
    }
    std::println("{} {}", b.kept(), b.hooked(5));
    var s = odd::Slot<std::string>::new("volt");
    var t = odd::Slot<i32>::new(9);
    std::println("{} {} {}", s.value(), s.uses(), t.value());
    val p = odd::packed();
    std::println("{} {}", p.size(), p.flag());
    val pawn_at: pawn = { at: 0 };
    std::println("{}", odd::play(&pawn_at));
    val row = odd::row();
    std::println("{} {} {} {} {}", row.has(16), row.top() ?? 0, row.first(), row.name(), row.count(|| (x: i32&) -> bool {
        return *x > 15;
    }));
    var n: i32 = 18;
    odd::double(&n);
    std::println("{} {} {}", odd::starts("volt", 'v'), n, odd::odd(3));
    val kept = odd::Boxed<odd::Tag>::new(odd::tag());
    std::println("{}", kept.value().text());
    std::print("{} {} {} ", odd::word(odd::Word::match_), odd::word(odd::Word::match__), odd::word(odd::Word::Other));
    std::println("{} {}", odd::next_word(odd::Word::match_) == odd::Word::match__, odd::minus(5, 2));
    std::println("{} {} {} {}", odd::matched().match_(), odd::a_token().at, odd::spawn::spawn(), odd::spawn(10));
    std::println("{} {} {}", odd::trouble(0) catch 0, odd::trouble(1).err, odd::trouble(2).err);
    val q = odd::Queue::new(2);
    std::print("{} {} {} ", q.take(), q.try_take() catch 9, q.try_take().err);
    std::println("{} {}", odd::open(14), odd::try_open(15) ?? 0);
}
