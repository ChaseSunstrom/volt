//! Use a Volt package from Zig: in build.zig,
//!
//!     const volt = @import("volt.zig");
//!     volt.addPackage(b, exe, "mathlib", "volt/mathlib");
//!
//! and in the code, `const mathlib = @import("mathlib");`. It runs voltc lib NAME --static (with
//! --release unless the program's a Debug build) and voltc bindings NAME --lang zig, links the one
//! and makes the other module NAME. voltc comes from $VOLTC, else the PATH; std from $VOLT_STD, else
//! voltc's own. voltc builds for the machine it runs on, so a program for another is an error.
const std = @import("std");
const builtin = @import("builtin");

pub fn addPackage(b: *std.Build, compile: *std.Build.Step.Compile, name: []const u8, dir: []const u8) void {
    const voltc = b.graph.environ_map.get("VOLTC") orelse "voltc";
    // --pkg NAME=DIR: an absolute DIR as it is, a relative one from the build root
    const lib = b.addSystemCommand(&.{ voltc, "lib", name, "--pkg" });
    const bindings = b.addSystemCommand(&.{ voltc, "bindings", name, "--pkg" });
    if (std.fs.path.isAbsolute(dir)) {
        lib.addArg(b.fmt("{s}={s}", .{ name, dir }));
        bindings.addArg(b.fmt("{s}={s}", .{ name, dir }));
    } else {
        lib.addPrefixedDirectoryArg(b.fmt("{s}=", .{name}), b.path(dir));
        bindings.addPrefixedDirectoryArg(b.fmt("{s}=", .{name}), b.path(dir));
    }
    bindings.addArgs(&.{ "--lang", "zig" });
    if (b.graph.environ_map.get("VOLT_STD")) |s| {
        lib.addArgs(&.{ "--std", s });
        bindings.addArgs(&.{ "--std", s });
    }
    // (by its name: .Debug is .debug from Zig 0.17 on)
    if (compile.root_module.optimize) |o| {
        if (!std.ascii.eqlIgnoreCase(@tagName(o), "debug")) lib.addArg("--release");
    }
    lib.addArgs(&.{ "--static", "-o" });
    const archive = lib.addOutputFileArg(b.fmt("lib{s}.a", .{name}));
    bindings.addArg("-o");
    const source = bindings.addOutputFileArg(b.fmt("{s}.zig", .{name}));
    // voltc runs every build (it's quick, and Zig doesn't know which .volt files it reads)
    lib.has_side_effects = true;
    bindings.has_side_effects = true;
    compile.root_module.addImport(name, b.createModule(.{ .root_source_file = source }));
    compile.root_module.addObjectFile(archive);
    compile.root_module.link_libc = true;
    const target = compile.rootModuleTarget();
    if (target.os.tag != builtin.os.tag or target.cpu.arch != builtin.cpu.arch) {
        const why = b.fmt("voltc builds a library for this machine ({t}-{t}), and {s} is being built for {t}-{t}", .{ builtin.cpu.arch, builtin.os.tag, compile.name, target.cpu.arch, target.os.tag });
        lib.step.dependOn(&b.addFail(why).step);
    }
    // the runtime's threads and math (Windows has neither apart)
    if (target.os.tag != .windows) {
        compile.root_module.linkSystemLibrary("m", .{});
        compile.root_module.linkSystemLibrary("pthread", .{});
    }
}
