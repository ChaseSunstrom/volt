// tests/run/c_constants.volt through the C backend
// flags: --backend c tests/run/c_constants.volt
// expect: DEC_BIG i64 4294967295
// expect: HEX_BIG u32 4294967295
// expect: HEX_TOP u32 2147483648
// expect: SHIFTED i32 -2147483648
// expect: BELL i32 7
// expect: NUL_CHAR i32 0
// expect: HIGH_CHAR bool true
// expect: TWO_CHARS i32 24930
// expect: CUT u8 44
// expect: CUT_TYPEDEF u8 1
// expect: TRUNCATED i32 3
// expect: MINUS_ONE_UL u64 18446744073709551615
// expect: NEGATIVE_BYTE i8 -56
// expect: THIRD f32 0.33333334
// expect: WRAPS i32 0
// expect: ALL_BITS u32 4294967295
// expect: PICKED i32 121
// expect: SIZED u64 12
// expect: IS_SET bool true
// expect: FOURCC u32 842094158
// expect: K_NEXT kinds 17
// expect: K_LAST kinds 2
// expect: INT64_MIN i64 -9223372036854775808
// expect: UINT64_MAX u64 18446744073709551615
// expect: HUGE_VAL f64 inf
// expect: true
// expect: 17
