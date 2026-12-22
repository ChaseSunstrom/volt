// @bitcast in a global's initializer: numbers only, of one size, and no NaN a constant can't be
val signaling: f32 = @bitcast<f32>(@cast<u32>(0x7fa00001));
val short: f32 = @bitcast<f32>(@cast<u64>(1));
comptime fn of_bool() -> u8 { return @bitcast<u8>(true); }
val flag: u8 = of_bool();

fn main() -> void {}
// error: a NaN with a sign or payload can't be a compile-time constant
// error: @bitcast needs types of one size: u64 is 8 bytes, f32 is 4
// error: @bitcast from bool to u8 doesn't run at compile time, only between numbers
