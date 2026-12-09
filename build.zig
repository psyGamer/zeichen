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

pub fn build(b: *std.Build) !void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const enable_example = b.option(bool, "example", "Builds the example project") orelse false;
    const log_level = b.option(std.log.Level, "log-level", "Specifies the minimum log level") orelse std.log.Level.warn;

    const system_backend = b.option(SystemBackend, "system-backend", "Backend used for system integration") orelse .none;
    const render_backend = b.option(RenderBackend, "render-backend", "Backend used for glyph rendering") orelse .freetype;
    const shape_backend = b.option(ShapeBackend, "shape-backend", "Backend used for text shaping") orelse .kb;

    const enable_freetype = render_backend == .freetype;
    const enable_kb = shape_backend == .kb;
    const enable_stb_image_resize2 = enable_freetype;

    var imports: std.ArrayList(std.Build.Module.Import) = .empty;

    const translate_c = b.dependency("translate_c", .{});

    if (enable_freetype) {
        var freetype_options: Translator.Options = .{
            .c_source_file = b.addWriteFiles().add("freetype.h",
                \\#include <freetype/freetype.h>
                \\#include <freetype/ftglyph.h>
            ),
            .target = target,
            .optimize = optimize,
        };

        const freetype_trans: Translator = b: {
            if (b.systemIntegrationOption("freetype", .{})) {
                freetype_options.link_system_libs = &.{
                    .{ .name = "freetype2", .options = .{ .use_pkg_config = .force } },
                };
                break :b .init(translate_c, freetype_options);
            } else {
                const freetype_dep = try b.dependencyLazy("freetype", .{});
                const trans: Translator = .init(translate_c, freetype_options);
                trans.addIncludePath(freetype_dep.path("include"));
                trans.linkLibrary(freetype_dep.artifact("freetype"));
                break :b trans;
            }
        };

        try imports.append(b.allocator, .{ .name = "freetype", .module = freetype_trans.mod });
    }

    if (enable_kb) {
        const kb_dep = try b.dependencyLazy("kb", .{});

        const kb_mod = b.createModule(.{
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        kb_mod.addCSourceFile(.{
            .flags = &.{"-fno-sanitize=alignment"},
            .file = b.addWriteFiles().add("kb_text_shape.c",
                \\#include <stddef.h>
                \\
                \\void *zeichen_malloc(void *library, size_t size);
                \\void zeichen_free(void *library, void *pointer);
                \\
                \\#define KBTS_MALLOC(Data, Size) zeichen_malloc(Data, Size)
                \\#define KBTS_FREE(Data, Pointer) zeichen_free(Data, Pointer)
                \\
                \\#define KB_TEXT_SHAPE_IMPLEMENTATION
                \\#include <kb_text_shape.h>
            ),
            .language = .c,
        });
        kb_mod.addIncludePath(kb_dep.path(""));

        const kb_trans: Translator = .init(translate_c, .{
            .c_source_file = b.addWriteFiles().add("kb.h",
                \\#include <kb_text_shape.h>
            ),
            .target = target,
            .optimize = optimize,
        });
        kb_trans.addIncludePath(kb_dep.path(""));
        kb_trans.addObject(b.addObject(.{
            .name = "kb",
            .root_module = kb_mod,
        }));

        try imports.append(b.allocator, .{ .name = "kb", .module = kb_trans.mod });
    }

    if (enable_stb_image_resize2) {
        const stb_dep = try b.dependencyLazy("stb_image_resize2", .{});

        const stb_mod = b.createModule(.{
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        stb_mod.addCSourceFile(.{
            .flags = &.{"-fno-sanitize=alignment"},
            .file = b.addWriteFiles().add("stb_image_resize2.c",
                \\#include <stddef.h>
                \\
                \\void *zeichen_malloc(void *library, size_t size);
                \\void zeichen_free(void *library, void *pointer);
                \\
                \\#define STBIR_MALLOC(size, user_data) zeichen_malloc(user_data, size)
                \\#define STBIR_FREE(ptr, user_data) zeichen_free(user_data, ptr)
                \\
                \\#define STB_IMAGE_RESIZE_IMPLEMENTATION
                \\#include <stb_image_resize2.h>
            ),
            .language = .c,
        });
        stb_mod.addIncludePath(stb_dep.path(""));

        const stb_trans: Translator = .init(translate_c, .{
            .c_source_file = b.addWriteFiles().add("stb_image_resize2.h",
                \\#include <stb_image_resize2.h>
            ),
            .target = target,
            .optimize = optimize,
        });
        stb_trans.addIncludePath(stb_dep.path(""));
        stb_trans.addObject(b.addObject(.{
            .name = "stb_image_resize2",
            .root_module = stb_mod,
        }));

        try imports.append(b.allocator, .{ .name = "stb_image_resize2", .module = stb_trans.mod });
    }

    const options = b.addOptions();
    options.addOption(std.log.Level, "log_level", log_level);
    options.addOption(SystemBackend, "system_backend", system_backend);
    options.addOption(RenderBackend, "render_backend", render_backend);
    options.addOption(ShapeBackend, "shape_backend", shape_backend);
    try imports.append(b.allocator, .{ .name = "build-options", .module = options.createModule() });

    const mod = b.addModule("zeichen", .{
        .target = target,
        .optimize = optimize,
        .root_source_file = b.path("src/lib.zig"),
        .imports = try imports.toOwnedSlice(b.allocator),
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
    });

    const impl_path = b.addWriteFiles().add("kb_text_shape.c",
        \\#define KB_TEXT_SHAPE_IMPLEMENTATION
        \\#include <kb_text_shape.h>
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
