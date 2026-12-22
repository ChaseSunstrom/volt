// a struct, an enum or a block without its '}' is said where it opens, not at the next item
struct file {
    handle: i32;

fn after_struct() -> void {
}

enum color {
    RED,
    GREEN

struct after_enum {
    x: i32;
}

struct pair { a: i32; b: i32;

public fn after_line() -> void {
}

fn block() -> void {
    while (true) {
        return;
    }

<T: type> fn after_block(x: T) -> void {
}

fn other_block() -> void {
    loop {
        return;
    }

async fn after_other() -> void {
}

fn main() -> void {
}
