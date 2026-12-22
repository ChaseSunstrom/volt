// std::fmt::write reads its values before the first text goes out, and writing may move the writer's
// storage: a value that is the writer, a part of it, or a view of it warns, and so does a view read
// after the write. Copies, numbers and other containers don't
use std::io;
use std::text;
use std::vec;

struct page {
    title: std::string;
    body: std::string;
    lines: i32;
}

struct bytes {
    all: std::vec<u8>;
}
@attributes([@invalidates])
attach fn write_str(this: bytes&, s: str) -> void {
    this.all.extend(@cast<u8[..]>(s)) catch @panic("out of memory");
}

fn add(out: std::string&, p: page&) -> void {
    std::fmt::write(out, "<{}>", out.as_str());
    std::fmt::write(&p.body, "{}: {}", p.title, p.body);
    std::fmt::write(&p.body, "{} {}", p.title.as_str(), p.lines);
}

fn main() -> void {
    var s = std::string::from("abcdefghijklmnopqrstuvwxyz");
    std::fmt::write(&s, "[{}]", s.as_str());
    std::fmt::write(&s, "[{}]", s);
    std::fmt::write(&s, "[{s}]");
    val old = s.as_str();
    std::fmt::write(&s, "{}{}", 1, old[0..2]);
    std::println("{}", old);
    std::fmt::write(&s, "{} {}", s.len(), copy s);
    var t = std::string::from("t");
    std::fmt::write(&t, "{}{}", s, s.as_str());
    var p: page = { title: copy s, body: copy t, lines: 1 };
    add(&t, &p);
    var b: bytes = { all: {} };
    std::fmt::write(&b, "({}{})", b.all.len, b.all.items());
}
