// tests/run/c_read_macros.volt through the C backend
// flags: --backend c tests/run/c_read_macros.volt
// expect: 4
// expect: 9 c::pt { x: 1, y: 2 }
// expect: 5 5
// expect: 1 2
// expect: 4
// expect: c::pt { x: 7, y: 8 } 1.5
// expect: true false
// expect: 18446744073709551615 c::pt { x: 1, y: 1 }
// expect: 4 42
// expect: -2
// expect: 5 5
// expect: 8 2.5 title second
// expect: 5 c::pt { x: 3, y: 4 }
