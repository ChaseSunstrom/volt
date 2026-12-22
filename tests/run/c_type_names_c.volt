// tests/run/c_type_names.volt through the C backend
// flags: --backend c tests/run/c_type_names.volt
// expect: 5 1
// expect: 2 3
// expect: c::point_t { x: 5, y: 6 } 4
// expect: 9 3
// expect: 9
// expect: c::point_t { x: 1, y: 2 }
