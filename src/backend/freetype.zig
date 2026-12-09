const std = @import("std");
const c = @import("freetype");
const Library = @import("../lib.zig");

pub const log_scope = .zeichen_freetype;
pub const backend_error = error.FreeType;

const log = std.log.scoped(log_scope);

const Backend = @This();
const Error = Library.Error || error{FreeType};

pub const Font = struct {
    handle: c.FT_Face,

    pub fn initFromData(backend: Backend, data: []const u8) Error!Font {
        var handle: c.FT_Face = undefined;
        // TODO: Support face indices
        try check(c.FT_New_Memory_Face(backend.library, data.ptr, @intCast(data.len), 0, &handle), "create face from memory");

        return .{ .handle = handle };
    }

    pub fn deinit(font: *Font, _: Backend) void {
        check(c.FT_Done_Face(font.handle), "destroy face") catch {};
    }
};

library: c.FT_Library,

pub fn init(_: std.mem.Allocator) Error!Backend {
    var library: c.FT_Library = undefined;
    try check(c.FT_Init_FreeType(&library), "initialize library");

    log.info("Initialized FreeType backend", .{});
    return .{
        .library = library,
    };
}

pub fn deinit(backend: *Backend) void {
    check(c.FT_Done_FreeType(backend.library), "deinitialize library") catch {};
    log.info("Deinitialized FreeType backend", .{});
}

pub fn renderGlyph(_: Backend, library: *Library, options: Library.GlyphOptions) Error!Library.GlyphTexture {
    const font: *Font = library.getBackendFont(options.font, Backend);

    const unit_size = 1 << 6;
    const point_size_fixed: c.FT_F26Dot6 = @intFromFloat(options.size_pt * unit_size);
    try check(c.FT_Set_Char_Size(font.handle, point_size_fixed, point_size_fixed, 0, 0), "apply font size");

    var load_flags: c.FT_Int32 = c.FT_LOAD_DEFAULT | c.FT_LOAD_RENDER;

    if (!options.hinting) {
        load_flags |= c.FT_LOAD_NO_HINTING;
    }
    switch (options.render_mode) {
        .monochrome => load_flags |= c.FT_LOAD_MONOCHROME | c.FT_LOAD_TARGET_MONO,
        .grayscale => load_flags |= c.FT_LOAD_TARGET_LIGHT,
        .color => load_flags |= c.FT_LOAD_COLOR,
        .horizontal_subpixel => load_flags |= c.FT_LOAD_TARGET_LCD,
        .vertical_subpixel => load_flags |= c.FT_LOAD_TARGET_LCD_V,
    }

    var delta: c.FT_Vector = .{
        .x = @divFloor(@as(c.FT_F26Dot6, options.subpixel_x), @divExact(Library.subpixel_resolution, unit_size)),
        .y = @divFloor(@as(c.FT_F26Dot6, options.subpixel_y), @divExact(Library.subpixel_resolution, unit_size)),
    };
    c.FT_Set_Transform(font.handle, null, &delta);

    try check(c.FT_Load_Glyph(font.handle, options.id, load_flags), "load glyph");

    var glyph: c.FT_Glyph = undefined;
    try check(c.FT_Get_Glyph(font.handle.*.glyph, &glyph), "get glyph");
    errdefer c.FT_Done_Glyph(glyph);

    const render_mode: c.FT_Render_Mode = switch (options.render_mode) {
        .monochrome => c.FT_RENDER_MODE_MONO,
        .grayscale, .color => c.FT_RENDER_MODE_LIGHT,
        .horizontal_subpixel => c.FT_RENDER_MODE_LCD,
        .vertical_subpixel => c.FT_RENDER_MODE_LCD_V,
    };
    try check(c.FT_Glyph_To_Bitmap(&glyph, render_mode, null, @intFromBool(true)), "convert glyph to bitmap");

    const bitmap_glyph: c.FT_BitmapGlyph = @ptrCast(glyph);
    const bitmap = bitmap_glyph.*.bitmap;

    if (bitmap.buffer == null) {
        return .{
            .width = 0,
            .height = 0,
            .offset_x = 0,
            .offset_y = 0,
            .data = undefined,
            .data_len = 0,
        };
    }
    const offset_x: i8 = @intCast(font.handle.*.glyph.*.bitmap_left);
    const offset_y: i8 = @intCast(-font.handle.*.glyph.*.bitmap_top);

    log.debug("Rendered glyph texture for ID {} ({}x{}): Source Format: {}, Destination Format: {t}", .{ options.id, bitmap.width, bitmap.rows, bitmap.pixel_mode, options.output_format });
    switch (options.output_format) {
        .monochrome_1bpp => {
            const width = bitmap.width;
            const height = bitmap.rows;
            const stride = @divCeil(width, 8);
            const byte_width: u32 = @intCast(@min(stride, bitmap.pitch));
            const data = try library.allocator.alloc(u8, stride * height);

            var src: [*]const u8 = bitmap.buffer;
            var dst: [*]u8 = data.ptr;

            for (0..height) |_| {
                switch (bitmap.pixel_mode) {
                    c.FT_PIXEL_MODE_MONO => {
                        @memcpy(dst[0..byte_width], src[0..byte_width]);
                    },
                    c.FT_PIXEL_MODE_GRAY, c.FT_PIXEL_MODE_LCD, c.FT_PIXEL_MODE_LCD_V => {
                        @memset(dst[0..stride], 0);
                        for (0..bitmap.width) |x| {
                            if (src[x] >= 0x80)
                                dst[@divFloor(x, 8)] |= @as(u8, 1) << @intCast(x % 8);
                        }
                    },
                    c.FT_PIXEL_MODE_BGRA => {
                        @memset(dst[0..stride], 0);
                        for (0..width) |x| {
                            const b = @as(f32, @floatFromInt(src[x * 4 + 0])) / std.math.maxInt(u8);
                            const g = @as(f32, @floatFromInt(src[x * 4 + 1])) / std.math.maxInt(u8);
                            const r = @as(f32, @floatFromInt(src[x * 4 + 2])) / std.math.maxInt(u8);
                            const a = @as(f32, @floatFromInt(src[x * 4 + 3])) / std.math.maxInt(u8);

                            const y = if (a == 0) 0 else srgbToLuma(r / a, g / a, b / a);
                            if (y >= 0.5)
                                dst[@divFloor(x, 8)] |= @as(u8, 1) << @intCast(x % 8);
                        }
                    },
                    else => {
                        @memset(dst[0..stride], 0);
                        log.err("Unsupported bitmap pixel mode {} for output format {t}", .{ bitmap.pixel_mode, options.output_format });
                    },
                }

                if (bitmap.pitch >= 0)
                    src += @abs(bitmap.pitch)
                else
                    src -= @abs(bitmap.pitch);
                dst += stride;
            }

            return .{
                .width = width,
                .height = height,
                .offset_x = offset_x,
                .offset_y = offset_y,
                .data = data.ptr,
                .data_len = data.len,
            };
        },
        .grayscale_8bpp => {
            const width = bitmap.width;
            const height = bitmap.rows;
            const stride = width;
            const byte_width: u32 = @intCast(@min(stride, bitmap.pitch));
            const data = try library.allocator.alloc(u8, stride * height);

            var src: [*]const u8 = bitmap.buffer;
            var dst: [*]u8 = data.ptr;

            for (0..height) |_| {
                switch (bitmap.pixel_mode) {
                    c.FT_PIXEL_MODE_MONO => {
                        for (0..width) |x| {
                            if (src[@divFloor(x, 8)] & (@as(u8, 1) << @intCast(x % 8)) != 0) {
                                dst[x] = 0xFF;
                            } else {
                                dst[x] = 0x00;
                            }
                        }
                    },
                    c.FT_PIXEL_MODE_GRAY, c.FT_PIXEL_MODE_LCD, c.FT_PIXEL_MODE_LCD_V => {
                        @memcpy(dst[0..byte_width], src[0..byte_width]);
                    },
                    c.FT_PIXEL_MODE_BGRA => {
                        for (0..width) |x| {
                            const b = @as(f32, @floatFromInt(src[x * 4 + 0])) / std.math.maxInt(u8);
                            const g = @as(f32, @floatFromInt(src[x * 4 + 1])) / std.math.maxInt(u8);
                            const r = @as(f32, @floatFromInt(src[x * 4 + 2])) / std.math.maxInt(u8);
                            const a = @as(f32, @floatFromInt(src[x * 4 + 3])) / std.math.maxInt(u8);

                            const y = if (a == 0) 0 else srgbToLuma(r / a, g / a, b / a);
                            dst[x] = @intFromFloat(y * std.math.maxInt(u8));
                        }
                    },
                    else => {
                        @memset(dst[0..stride], 0);
                        log.err("Unsupported bitmap pixel mode {} for output format {t}", .{ bitmap.pixel_mode, options.output_format });
                    },
                }

                if (bitmap.pitch >= 0)
                    src += @abs(bitmap.pitch)
                else
                    src -= @abs(bitmap.pitch);
                dst += stride;
            }

            return .{
                .width = width,
                .height = height,
                .offset_x = offset_x,
                .offset_y = offset_y,
                .data = data.ptr,
                .data_len = data.len,
            };
        },
        .rgb_24bpp => {
            const width = if (bitmap.pixel_mode == c.FT_PIXEL_MODE_LCD)
                bitmap.width / 3
            else
                bitmap.width;
            const stride = width * 3;
            const height = bitmap.rows;
            const byte_width: u32 = @intCast(@min(stride, bitmap.pitch));
            const data = try library.allocator.alloc(u8, stride * height);

            var src: [*]const u8 = bitmap.buffer;
            var dst: [*]u8 = data.ptr;

            for (0..height) |_| {
                switch (bitmap.pixel_mode) {
                    c.FT_PIXEL_MODE_MONO => {
                        for (0..width) |x| {
                            if (src[@divFloor(x, 8)] & (@as(u8, 1) << @intCast(x % 8)) != 0) {
                                dst[x * 3 + 0] = 0xFF;
                                dst[x * 3 + 1] = 0xFF;
                                dst[x * 3 + 2] = 0xFF;
                            } else {
                                dst[x * 3 + 0] = 0x00;
                                dst[x * 3 + 1] = 0x00;
                                dst[x * 3 + 2] = 0x00;
                            }
                        }
                    },
                    c.FT_PIXEL_MODE_GRAY, c.FT_PIXEL_MODE_LCD_V => {
                        for (0..width) |x| {
                            dst[x * 3 + 0] = src[x];
                            dst[x * 3 + 1] = src[x];
                            dst[x * 3 + 2] = src[x];
                        }
                    },
                    c.FT_PIXEL_MODE_LCD => {
                        @memcpy(dst[0..byte_width], src[0..byte_width]);
                    },
                    c.FT_PIXEL_MODE_BGRA => {
                        for (0..width) |x| {
                            const b = @as(f32, @floatFromInt(src[x * 4 + 0])) / std.math.maxInt(u8);
                            const g = @as(f32, @floatFromInt(src[x * 4 + 1])) / std.math.maxInt(u8);
                            const r = @as(f32, @floatFromInt(src[x * 4 + 2])) / std.math.maxInt(u8);
                            const a = @as(f32, @floatFromInt(src[x * 4 + 3])) / std.math.maxInt(u8);

                            dst[x * 3 + 0] = @intFromFloat((if (a == 0) 0 else r / a) * std.math.maxInt(u8));
                            dst[x * 3 + 1] = @intFromFloat((if (a == 0) 0 else g / a) * std.math.maxInt(u8));
                            dst[x * 3 + 2] = @intFromFloat((if (a == 0) 0 else b / a) * std.math.maxInt(u8));
                        }
                    },
                    else => {
                        @memset(dst[0..stride], 0);
                        log.err("Unsupported bitmap pixel mode {} for output format {t}", .{ bitmap.pixel_mode, options.output_format });
                    },
                }

                if (bitmap.pitch >= 0)
                    src += @abs(bitmap.pitch)
                else
                    src -= @abs(bitmap.pitch);
                dst += stride;
            }

            return .{
                .width = width,
                .height = height,
                .offset_x = offset_x,
                .offset_y = offset_y,
                .data = data.ptr,
                .data_len = data.len,
            };
        },
        .rgba_32bpp, .argb_premultiplied_32bpp => {
            const width = if (bitmap.pixel_mode == c.FT_PIXEL_MODE_LCD)
                bitmap.width / 3
            else
                bitmap.width;
            const stride = width * 4;
            const height = bitmap.rows;
            const data = try library.allocator.alloc(u8, stride * height);

            var src: [*]const u8 = bitmap.buffer;
            var dst: [*]u8 = data.ptr;

            for (0..height) |_| {
                switch (bitmap.pixel_mode) {
                    c.FT_PIXEL_MODE_MONO => {
                        for (0..width) |x| {
                            if (src[@divFloor(x, 8)] & (@as(u8, 1) << @intCast(x % 8)) != 0) {
                                dst[x * 4 + 0] = 0xFF;
                                dst[x * 4 + 1] = 0xFF;
                                dst[x * 4 + 2] = 0xFF;
                                dst[x * 4 + 3] = 0xFF;
                            } else {
                                dst[x * 4 + 0] = 0x00;
                                dst[x * 4 + 1] = 0x00;
                                dst[x * 4 + 2] = 0x00;
                                dst[x * 4 + 3] = 0x00;
                            }
                        }
                    },
                    c.FT_PIXEL_MODE_GRAY, c.FT_PIXEL_MODE_LCD_V => {
                        for (0..width) |x| {
                            switch (options.output_format) {
                                .rgba_32bpp => {
                                    dst[x * 4 + 0] = src[x];
                                    dst[x * 4 + 1] = src[x];
                                    dst[x * 4 + 2] = src[x];
                                    dst[x * 4 + 3] = 0xFF;
                                },
                                .argb_premultiplied_32bpp => {
                                    dst[x * 4 + 0] = 0xFF;
                                    dst[x * 4 + 1] = src[x];
                                    dst[x * 4 + 2] = src[x];
                                    dst[x * 4 + 3] = src[x];
                                },
                                else => unreachable,
                            }
                        }
                    },
                    c.FT_PIXEL_MODE_LCD => {
                        for (0..width) |x| {
                            switch (options.output_format) {
                                .rgba_32bpp => {
                                    dst[x * 4 + 0] = src[x * 3 + 0];
                                    dst[x * 4 + 1] = src[x * 3 + 1];
                                    dst[x * 4 + 2] = src[x * 3 + 2];
                                    dst[x * 4 + 3] = 0xFF;
                                },
                                .argb_premultiplied_32bpp => {
                                    dst[x * 4 + 0] = src[x * 3 + 0];
                                    dst[x * 4 + 1] = src[x * 3 + 1];
                                    dst[x * 4 + 2] = src[x * 3 + 2];
                                    dst[x * 4 + 3] = 0xFF;
                                },
                                else => unreachable,
                            }
                        }
                    },
                    c.FT_PIXEL_MODE_BGRA => {
                        for (0..bitmap.width) |x| {
                            const b = @as(f32, @floatFromInt(src[x * 4 + 0])) / std.math.maxInt(u8);
                            const g = @as(f32, @floatFromInt(src[x * 4 + 1])) / std.math.maxInt(u8);
                            const r = @as(f32, @floatFromInt(src[x * 4 + 2])) / std.math.maxInt(u8);
                            const a = @as(f32, @floatFromInt(src[x * 4 + 3])) / std.math.maxInt(u8);

                            switch (options.output_format) {
                                .rgba_32bpp => {
                                    dst[x * 4 + 0] = @intFromFloat((if (a == 0) 0 else r / a) * std.math.maxInt(u8));
                                    dst[x * 4 + 1] = @intFromFloat((if (a == 0) 0 else g / a) * std.math.maxInt(u8));
                                    dst[x * 4 + 2] = @intFromFloat((if (a == 0) 0 else b / a) * std.math.maxInt(u8));
                                    dst[x * 4 + 3] = @intFromFloat(a * std.math.maxInt(u8));
                                },
                                .argb_premultiplied_32bpp => {
                                    dst[x * 4 + 0] = @intFromFloat(a * std.math.maxInt(u8));
                                    dst[x * 4 + 1] = @intFromFloat(r * std.math.maxInt(u8));
                                    dst[x * 4 + 2] = @intFromFloat(g * std.math.maxInt(u8));
                                    dst[x * 4 + 3] = @intFromFloat(b * std.math.maxInt(u8));
                                },
                                else => unreachable,
                            }
                        }
                    },
                    else => {
                        @memset(dst[0..stride], 0);
                        log.err("Unsupported bitmap pixel mode {} for output format {t}", .{ bitmap.pixel_mode, options.output_format });
                    },
                }

                if (bitmap.pitch >= 0)
                    src += @abs(bitmap.pitch)
                else
                    src -= @abs(bitmap.pitch);
                dst += stride;
            }

            return .{
                .width = width,
                .height = height,
                .offset_x = offset_x,
                .offset_y = offset_y,
                .data = data.ptr,
                .data_len = data.len,
            };
        },
    }
}

pub fn freeGlyph(_: Backend, library: *Library, texture: Library.GlyphTexture) void {
    library.allocator.free(texture.data[0..texture.data_len]);
}

fn srgbToLuma(r: f32, g: f32, b: f32) f32 {
    // Why wouldn't you trust an Anime Girl the internet? (https://vt.social/@lina/115303461463719293)
    return 0.299 * r + 0.518 * g + 0.183 * b;
}

inline fn check(err: c.FT_Error, desc: []const u8) !void {
    if (err == c.FT_Err_Ok) {
        @branchHint(.likely);
        return;
    }

    log.err("Failed to {s}: {s}", .{ desc, std.mem.span(c.FT_Error_String(err)) });
    return backend_error;
}
