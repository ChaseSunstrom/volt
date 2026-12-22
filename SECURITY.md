# Security

Volt is young: there are no releases yet, and only the `main` branch gets fixes.

Report a vulnerability privately through GitHub, on the repository's
[Security tab](https://github.com/ChaseSunstrom/volt/security), with **Report a vulnerability**. If that
button isn't there, open an issue that only asks for a private way to reach the maintainer, without
the details. Say what it lets someone do, and include the smallest program, package or input that
shows it.

What counts:

- voltc generating code that misses a check the language promises (a bounds check in a release build,
  a debug build's overflow trap), or std reading or writing past what it's given;
- voltc, bolt or the language server running code, or reading or writing files, that building or
  opening the project shouldn't. A dependency's build file does run code, as Cargo's build scripts
  do: that's how it works;
- `libvoltvm`'s sandbox letting a script reach what the host kept from it.

A crash or hang in the compiler is an ordinary bug: open an issue. So is memory misuse in a program
that Volt never promised to catch (it has no borrow checker; see
[Safety](https://chasesunstrom.github.io/volt/guide/safety/) for what it does promise).
