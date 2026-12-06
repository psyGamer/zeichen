const std = @import("std");

const Translator = @import("translate_c").Translator;

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const translate_c = b.dependency("translate_c", .{});

    const freetype_trans: Translator = .init(translate_c, .{
        .c_source_file = b.addWriteFiles().add("freetype.h",
            \\#include <freetype/freetype.h>
        ),
        .target = target,
        .optimize = optimize,
        .link_system_libs = &.{
            .{ .name = "freetype2", .options = .{ .use_pkg_config = .force } },
        },
    });

    const enable_example = b.option(bool, "example", "Builds the example project") orelse false;
    const log_level = b.option(std.log.Level, "log-level", "Specifies the minimum log level") orelse std.log.Level.warn;

    const options = b.addOptions();
    options.addOption(std.log.Level, "log_level", log_level);

    const mod = b.addModule("zeichen", .{
        .target = target,
        .optimize = optimize,
        .root_source_file = b.path("src/lib.zig"),
        .imports = &.{
            .{ .name = "build-options", .module = options.createModule() },
            .{ .name = "freetype", .module = freetype_trans.mod },
        },
    });
    const lib = b.addLibrary(.{
        .name = "zeichen",
        .linkage = .dynamic,
        .root_module = mod,
    });
    b.installArtifact(lib);

    if (enable_example) {
        const exe = b.addExecutable(.{
            .name = "zeichen-example",
            .root_module = b.createModule(.{
                .target = target,
                .optimize = optimize,
                .root_source_file = b.path("example/main.zig"),
                .imports = &.{
                    .{ .name = "zeichen", .module = mod },
                },
            }),
        });
        b.installArtifact(exe);

        const run = b.addRunArtifact(exe);
        run.addPassthruArgs();

        const run_step = b.step("run", "Runs the example project");
        run_step.dependOn(&run.step);
    }
}
