use std::io;
use std::text;
use std::process;
// arguments, the environment and output cross to another program and back as they are: any characters,
// quotes, backslashes and empty ones, and NUL bytes in what's printed. The program is this one again

fn child() -> void {
    for (i) in 2..std::process::arg_count() {
        std::print("[{}]", std::process::arg(i) ?? "?");
    }
    std::println(" {}", std::process::env("VOLT_\u{e9}") ?? "unset");
    std::print("a\0b");
    std::eprint("c\0\0d");
}

fn main() -> !void {
    if (std::process::arg_count() > 1) {
        child();
        return;
    }
    std::process::set_env("VOLT_\u{e9}", "\u{65e5}\u{672c} \u{1f600}");
    std::println("{}", std::process::env("VOLT_\u{e9}") ?? "unset");
    val me = std::process::exe_path() ?? @panic("no path");
    val args: str[9] = { me.as_str(), "child", "plain", "", "two words", "\u{e9}\u{65e5}\u{1f600}", "say \"hi\"", "ends in\\", "a\\\"b\\\\ c" };
    val r = try std::process::capture(args[..], "");
    val nl = r.out.as_str().find("\n") ?? 0;
    std::println("{}", r.out.as_str()[0..nl]);
    std::println("{} {}", r.out.len() - nl - 1, r.err.len());
    std::process::set_env("VOLT_\u{e9}", "");
    std::println("[{}]", std::process::env("VOLT_\u{e9}") ?? "unset");
    std::process::unset_env("VOLT_\u{e9}");
    std::println("[{}]", std::process::env("VOLT_\u{e9}") ?? "unset");
    // a NUL would cut an argument short
    val cut: str[2] = { me.as_str(), "a\0b" };
    std::println("{}", std::process::run(cut[..]).err);
}
// expect: 日本 😀
// expect: [plain][][two words][é日😀][say "hi"][ends in\][a\"b\\ c] 日本 😀
// expect: 3 4
// expect: []
// expect: [unset]
// expect: SPAWN_FAILED
