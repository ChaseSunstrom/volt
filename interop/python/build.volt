// python's build file: the C flags for Python.h and libpython, from python3-config ($PYTHON_CONFIG
// to pick another), or on Windows, where there's none, from the python on PATH ($PYTHON). bolt
// hands them to every package and program that depends on this one.
use std::io;

// what python3-config would say of a Windows python, a flag a line
val FLAGS = "import os, sys, sysconfig\nv = sysconfig.get_config_var\nprint('-I' + sysconfig.get_path('include'))\nprint('-L' + os.path.join(sys.base_prefix, 'libs'))\nprint('-lpython' + v('py_version_nodot') + (v('abi_thread') or ''))\n";

// what python3-config prints for these arguments, or null when it can't run
fn ask(argv: str[..]) -> std::string? {
    val r = std::process::capture(argv, "") catch return null;
    if (r.code != 0) {
        return null;
    }
    return std::string::from(r.out.as_str().trim());
}

fn main() -> void {
    if (@cfg("os", "windows") && std::process::env("PYTHON_CONFIG") == null) {
        val argv: str[3] = { std::process::env("PYTHON") ?? "python", "-c", FLAGS };
        val said = ask(argv[..]);
        if (said) {
            for (l) in said.as_str().lines().items() {
                bolt::cc_arg(l.trim());
            }
            return;
        }
        std::eprintln("python: can't run {}: install Python, or set $PYTHON to its python.exe", argv[0]);
        std::process::exit(1);
    }
    val tool = std::process::env("PYTHON_CONFIG") ?? "python3-config";
    val includes: str[2] = { tool, "--includes" };
    val inc = ask(includes[..]);
    if (inc == null) {
        std::eprintln("python: can't run {} --includes: install Python's development files, or set $PYTHON_CONFIG", tool);
        std::process::exit(1);
    }
    // --embed (Python 3.8+) adds -lpythonX.Y, which a program embedding the interpreter needs
    val embed: str[3] = { tool, "--ldflags", "--embed" };
    val plain: str[2] = { tool, "--ldflags" };
    var flags = inc ?? std::string::from("");
    flags.push(' ');
    flags.append((ask(embed[..]) ?? ask(plain[..]) ?? std::string::from("")).as_str());
    for (w) in flags.as_str().words().items() {
        bolt::cc_arg(w);
    }
}
