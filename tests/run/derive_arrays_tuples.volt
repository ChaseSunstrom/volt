// flags: --leak-check
// eq, cmp, hash and the derives through tuples and fixed arrays, wherever they are: in a derived
// struct's fields, in each other, in a vec, an optional or an enum's payload; as map keys and sorted.
// What from_json reads back says where it went wrong, and drops what it had made
use std::io;

@attributes([@derive(eq, hash, json)])
enum act { MOVE: (i32, i32), TAGS: std::string[2], NONE }

@attributes([@derive(eq, hash, json)])
struct pic {
    rgb: u8[3];
    at: (i32, std::string);
    grid: i32[2][2];
    marks: std::vec<(std::string, bool)>;
    maybe: (i32, i32)?;
    acts: act[2];
}

fn show(text: str) -> void {
    val v = std::json::parse(text) catch return;
    val p = pic::from_json(&v) catch |e| {
        std::println("{}", e);
        return;
    };
    std::println("{}", p.to_json().text());
}

fn main() -> !void {
    var p: pic = { rgb: { 1, 2, 3 }, at: (4, std::string::from("x")), grid: { { 1, 2 }, { 3, 4 } }, marks: {}, maybe: (5, 6), acts: { act::MOVE(1, 2), act::NONE } };
    try p.marks.push((std::string::from("m"), true));
    val q = copy p;
    std::println("{} {}", p == q, p.hash() == q.hash());
    p.rgb[2] = 9;
    std::println("{} {}", p == q, p.hash() == q.hash());
    val t = q.to_json().text();
    std::println("{}", t);
    show(t.as_str());
    show(t.as_str().replace("[1,2,3]", "[1,2]").as_str());
    show(t.as_str().replace("[1,2,3]", "[1,2,300]").as_str());
    show(t.as_str().replace("[4,\"x\"]", "[\"x\",4]").as_str());
    show(t.as_str().replace("[3,4]", "[3,null]").as_str());
    show(t.as_str().replace("[\"m\",true]", "[\"m\",true],[\"n\"]").as_str());
    show(t.as_str().replace("\"NONE\"", "{\"TAGS\":[\"a\",\"b\"]}").as_str());
    show(t.as_str().replace("\"NONE\"", "{\"TAGS\":[\"a\",7]}").as_str());
    var ps: std::vec<(i32, str)> = {};
    try ps.push((2, "b"));
    try ps.push((1, "z"));
    try ps.push((2, "a"));
    ps.items().sort();
    std::println("{}", ps.items());
    var m: std::sorted_map<(i32, i32), str> = {};
    m.put((1, 2), "a");
    m.put((0, 9), "b");
    m.put((1, 0), "c");
    for (e) in m.iter() {
        std::println("{} {}", *e.key, *e.value);
    }
    // map keys: tuples, arrays, integers of any width
    var seen: std::map<(i32, str), i32> = {};
    *seen.get_or_put((1, "a"), 0) += 1;
    *seen.get_or_put((1, "a"), 0) += 1;
    *seen.get_or_put((1, "b"), 0) += 1;
    var cells: std::set<i32[2]> = {};
    std::println("{} {} {} {}", seen.len, *(seen.get((1, "a")) ?? return), cells.add({ 1, 2 }), cells.add({ 1, 2 }));
    var wide: std::set<u128> = {};
    var odd: std::set<i7> = {};
    val top = @cast<u128>(1) << 100;
    std::println("{} {} {} {}", wide.add(1), wide.add(top), wide.contains(top), wide.contains(top + 1));
    std::println("{} {}", odd.add(-5), odd.contains(-5));
}
// expect: true true
// expect: false false
// expect: {"rgb":[1,2,3],"at":[4,"x"],"grid":[[1,2],[3,4]],"marks":[["m",true]],"maybe":[5,6],"acts":[{"MOVE":[1,2]},"NONE"]}
// expect: {"rgb":[1,2,3],"at":[4,"x"],"grid":[[1,2],[3,4]],"marks":[["m",true]],"maybe":[5,6],"acts":[{"MOVE":[1,2]},"NONE"]}
// expect: INVALID(.rgb: expected 3 elements, got 2)
// expect: INVALID(.rgb[2]: expected a u8, got 300)
// expect: INVALID(.at[0]: expected an i32, got "x")
// expect: INVALID(.grid[1][1]: expected an i32, got null)
// expect: INVALID(.marks[1]: expected 2 elements, got 1)
// expect: {"rgb":[1,2,3],"at":[4,"x"],"grid":[[1,2],[3,4]],"marks":[["m",true]],"maybe":[5,6],"acts":[{"MOVE":[1,2]},{"TAGS":["a","b"]}]}
// expect: INVALID(.acts[1].TAGS[1]: expected a string, got 7)
// expect: { (1, z), (2, a), (2, b) }
// expect: (0, 9) b
// expect: (1, 0) c
// expect: (1, 2) a
// expect: 2 2 true false
// expect: true true true false
// expect: true true
