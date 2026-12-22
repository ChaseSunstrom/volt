// a package that prints with no std: the C runtime formats what it's given (tests/run/no_std_char.volt)
@attributes([@intrinsic("println")])
public fn println() -> void;
