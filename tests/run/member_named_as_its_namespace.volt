// expect: 3 4 7 7
// expect: 1 true
// expect: 8 9 10
// a namespace with a fn or a type of its own name (an import's alias, `use { "shop.py" } as shop;`
// with a def shop): in it, a path through the name still reaches what the namespace has; and a fn
// next to a namespace of its name (Rust's `mod spawn; fn spawn`) doesn't hide it
use std::io;

namespace shop {
    struct item {
        n: i32;
    }

    fn shop(a: shop::item) -> i32 {
        return a.n;
    }

    fn sell() -> i32 {
        return shop::shop({ n: 3 });
    }

    attach fn make(static this: shop::item) -> shop::item {
        return { n: 4 };
    }

    fn made() -> i32 {
        return shop::item::make().n;
    }
}

namespace Bag {
    struct Bag {
        kind: Bag::Kind;
    }

    enum Kind {
        SMALL,
        BIG,
    }

    attach fn of(static this: Bag::Bag, k: Bag::Kind) -> Bag::Bag {
        return { kind: k };
    }

    fn big() -> Bag::Bag {
        return Bag::Bag::of(Bag::Kind::BIG);
    }

    fn same() -> Bag::Bag {
        return Bag::of(Bag::Kind::BIG);
    }
}

namespace task {
    fn spawn(x: i32) -> i32 {
        return x;
    }

    namespace spawn {
        fn spawn() -> i32 {
            return 9;
        }

        fn soon() -> i32 {
            return 10;
        }
    }
}

fn main() -> void {
    std::println("{} {} {} {}", shop::sell(), shop::made(), shop::shop({ n: 7 }), shop::item::make().n + 3);
    std::println("{} {}", @cast<i32>(Bag::big().kind), Bag::same().kind == Bag::Kind::BIG);
    std::println("{} {} {}", task::spawn(8), task::spawn::spawn(), task::spawn::soon());
}
