// the C name main is taken: the entry that calls the program's own main has it
export fn main() -> i32 {
    return 1;
}
// error: main_export.volt:2:11: error: main can't be extern or export
// flags: --message-format short
