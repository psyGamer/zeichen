const std = @import("std");

const Translator = @import("translate_c").Translator;

const SystemBackend = enum {
    none,
};
const RenderBackend = enum {
    none,
    freetype,
};
const ShapeBackend = enum {
    none,
    kb,
};

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const translate_c = b.dependency("translate_c", .{});

    const freetype_trans: Translator = .init(translate_c, .{
        .c_source_file = b.addWriteFiles().add("freetype.h",
            \\#include <freetype/freetype.h>
            \\#include <freetype/ftglyph.h>
        ),
        .target = target,
        .optimize = optimize,
        .link_system_libs = &.{
            .{ .name = "freetype2", .options = .{ .use_pkg_config = .force } },
        },
    });

    const kb_dep = b.dependency("kb", .{});
    const kb_obj = buildKb(b, target, optimize);
    const kb_trans: Translator = .init(translate_c, .{
        .c_source_file = b.addWriteFiles().add("kb.h",
            \\#include <kb_text_shape.h>
        ),
        .target = target,
        .optimize = optimize,
    });
    kb_trans.addIncludePath(kb_dep.path(""));
    kb_trans.addObject(kb_obj);

    const enable_example = b.option(bool, "example", "Builds the example project") orelse false;
    const log_level = b.option(std.log.Level, "log-level", "Specifies the minimum log level") orelse std.log.Level.warn;

    const system_backend = b.option(SystemBackend, "system-backend", "Backend used for system integration") orelse .none;
    const render_backend = b.option(RenderBackend, "render-backend", "Backend used for glyph rendering") orelse .none;
    const shape_backend = b.option(ShapeBackend, "shape-backend", "Backend used for text shaping") orelse .none;

    const options = b.addOptions();
    options.addOption(std.log.Level, "log_level", log_level);
    options.addOption(SystemBackend, "system_backend", system_backend);
    options.addOption(RenderBackend, "render_backend", render_backend);
    options.addOption(ShapeBackend, "shape_backend", shape_backend);

    const mod = b.addModule("zeichen", .{
        .target = target,
        .optimize = optimize,
        .root_source_file = b.path("src/lib.zig"),
        .strip = optimize != .debug,
        .imports = &.{
            .{ .name = "build-options", .module = options.createModule() },
            .{ .name = "freetype", .module = freetype_trans.mod },
            .{ .name = "kb", .module = kb_trans.mod },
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

fn buildKb(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) *std.Build.Step.Compile {
    const kb_dep = b.dependency("kb", .{});
    const kb_mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .strip = optimize != .debug,
    });

    const impl_path = b.addWriteFiles().add("kb_text_shape.c",
        \\#define KB_TEXT_SHAPE_IMPLEMENTATION
        \\#include "kb_text_shape.h"
    );

    kb_mod.addIncludePath(kb_dep.path(""));
    kb_mod.addCSourceFile(.{
        .flags = &.{"-fno-sanitize=alignment"},
        .file = impl_path,
        .language = .c,
    });

    return b.addObject(.{
        .name = "kb",
        .root_module = kb_mod,
    });
}
