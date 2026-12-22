// a float isn't a key: 0.0 == -0.0 though their bits differ, and a NaN isn't equal to itself
fn main() -> void {
    var m: std::map<f64, i32> = {};
    m.put(1.5, 1);
}
// error: f64 has no hash: 0.0 == -0.0 though their bits differ
