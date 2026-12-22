# Contributing to Volt

Bug reports, fixes and documentation are welcome. How the project works (one compiler, both
backends, tests first, the style of comments, fuzzing, the docs) is on the site:
[Contributing](https://chasesunstrom.github.io/volt/internals/contributing/), with
[Testing](https://chasesunstrom.github.io/volt/internals/testing/) for what each suite checks and
[Architecture](https://chasesunstrom.github.io/volt/internals/architecture/) for how voltc is laid out.

In short:

- **A bug**: open an issue with the smallest program that shows it. A crash or a wrong result from
  voltc on any input counts, however odd the input.
- **A change**: for more than a fix, open an issue first, so the design is agreed before the work.
- **Before a pull request**: a failing test that your change makes pass (`tests/run`, `tests/fail`,
  `tests/diag`), then

  ```sh
  cargo build && cargo test
  ```

  Tests for a language whose toolchain isn't installed are skipped; CI has most of them. For a
  change to the compiler, run the bootstrap check on the Contributing page too.
- **A security problem**: see [SECURITY.md](SECURITY.md), not an issue.

Volt is licensed under MIT or Apache-2.0, at the user's option; what you contribute is offered under
the same terms.
