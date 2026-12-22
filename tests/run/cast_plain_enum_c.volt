// tests/run/cast_plain_enum.volt through the C backend
// flags: --backend c tests/run/cast_plain_enum.volt
// expect: 200 200 200 200
// expect: inf 5000000000 5000000000 -5
// expect: 200 5000000000 true 2
// expect: RED C B LOW
// expect: 200 B B 1 true false
// expect: 5000000000 B
