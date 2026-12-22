// a field or payload whose type is wrong is one error, there, however many places use the struct
struct account {
    owner: str;
    balance: int;
}

enum shape {
    CIRCLE: radius,
    POINT,
}

fn open(owner: str) -> account {
    return { owner: owner, balance: 0 };
}

fn show(a: account&) -> void {
    val b = a.balance;
}

fn circle() -> shape {
    return shape::CIRCLE(1);
}

fn point() -> shape {
    return shape::POINT;
}

fn main() -> void {
    val a = open("ada");
    show(&a);
    circle();
    point();
}
