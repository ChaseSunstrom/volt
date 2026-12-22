// A program without indentation: where a line starts only decides how a mistake is said. A field that
// starts with a word that starts items too is still a field.
use std::io;

namespace ser {
public struct rename {
to: str;
}
}

struct user {
@attributes([ser::rename("user_id")])
id: u32;
@attributes([ser::rename("full_name")])
public name: str;
internal age: i32 = 3;
public type: i32 = 4;
test: i32 = 5;
}

type id = u32;

enum shape {
CIRCLE: i32,
NONE,
}

<T: type>
fn twice(
x: T,
) -> T {
return x
+ x;
}

attach fn total(this: user&) -> i32 {
if (this.age > 0) {
return this.age + this.type + this.test;
}
return 0;
}

fn main() -> void {
val u: user = { id: 7, name: "ann" };
val n: id = u.id;
val s: shape = shape::CIRCLE(2);
match (s) {
.CIRCLE(r) => {
std::println("{} {} {} {}", n, u.name, u.total(), twice(r));
},
.NONE => {},
}
}
// expect: 7 ann 12 4
