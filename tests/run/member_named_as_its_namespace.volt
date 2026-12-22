// expect: 3 4 7 7
// expect: 1 true
// a namespace with a fn or a type of its own name (an import's alias, `use { "shop.py" } as shop;`
// with a def shop): in it, a path through the name still reaches what the namespace has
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

fn main() -> void {
    std::println("{} {} {} {}", shop::sell(), shop::made(), shop::shop({ n: 7 }), shop::item::make().n + 3);
    std::println("{} {}", @cast<i32>(Bag::big().kind), Bag::same().kind == Bag::Kind::BIG);
}
