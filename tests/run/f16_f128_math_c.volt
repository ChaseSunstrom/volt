// tests/run/f16_f128_math.volt through the C backend
// flags: --backend c tests/run/f16_f128_math.volt
// expect: 0 0 2.5 2.5
// expect: inf inf
// expect: -0 1 1 -1
// expect: true false true true
// expect: { -7, -1.25, 0.1, 3.5, 1000 } { -7, -1.25, 0.1, 3.5, 1000 }
// expect: 0.10000000000000000000000000000000017 0.099999785 -0.1000000000000002
// expect: 0.10000000000000000000000000000000017 0.099999785 -0.1000000000000002
