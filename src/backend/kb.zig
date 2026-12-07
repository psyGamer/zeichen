const std = @import("std");
const c = @import("kb");
const Library = @import("../lib.zig");
const res = @import("../res.zig");

pub const name = "kb_text_shape";
pub const log_scope = .zeichen_kb;

const log = std.log.scoped(log_scope);

const Backend = @This();

pub const Font = struct {
    handle: c.kbts_font,
    info: c.kbts_font_info2_2,

    pub fn initFromData(backend: Backend, data: []const u8) !Font {
        var font: Font = undefined;

        // TODO: Support face indices
        font.handle = c.kbts_FontFromMemory(@constCast(data.ptr), @intCast(data.len), 0, kbAllocator, backend.allocator_data);
        if (c.kbts_FontIsValid(&font.handle) == 0) {
            try checkLoadFont(font.handle.Error);
        }

        font.info.Base.Size = @sizeOf(c.kbts_font_info2_2);
        c.kbts_GetFontInfo2(&font.handle, @ptrCast(&font.info));

        return font;
    }

    pub fn deinit(font: *Font, _: Backend) void {
        c.kbts_FreeFont(&font.handle);
    }
};

allocator_data: *std.mem.Allocator,

pub fn init(options: Library.InitOptions) !Backend {
    const allocator_data = try options.allocator.create(std.mem.Allocator);
    allocator_data.* = options.allocator;

    return .{ .allocator_data = allocator_data };
}

pub fn deinit(backend: Backend) void {
    const allocator = backend.allocator_data.*;

    allocator.destroy(backend.allocator_data);
}

pub fn shapeTextUtf8(backend: Backend, library: Library, options: Library.ShapeTextOptions) ![]const Library.ShapedGlyph {
    const context = c.kbts_CreateShapeContext(kbAllocator, backend.allocator_data);
    defer c.kbts_DestroyShapeContext(context);

    // Load fonts
    for (options.fonts) |handle| {
        const font = res.getBackendResource(library, .font, Backend, handle);
        _ = c.kbts_ShapePushFont(context, @constCast(&font.handle));
    }

    c.kbts_ShapeBegin(context, c.KBTS_DIRECTION_DONT_KNOW, c.KBTS_LANGUAGE_DONT_KNOW);
    c.kbts_ShapeUtf8(context, options.text.ptr, @intCast(options.text.len), c.KBTS_USER_ID_GENERATION_MODE_CODEPOINT_INDEX);
    c.kbts_ShapeEnd(context);

    var glyphs: std.ArrayList(Library.ShapedGlyph) = .empty;
    defer glyphs.deinit(library.allocator);

    var curr_x: f32 = 0.0;
    var curr_y: f32 = 0.0;
    var first_run = true;

    var run: c.kbts_run = undefined;
    while (c.kbts_ShapeRun(context, &run) != 0) {
        const font, const handle = for (options.fonts) |handle| {
            const font = res.getBackendResource(library, .font, Backend, handle);
            if (run.Font == &font.handle) {
                break .{ font, handle };
            }
        } else continue;

        const line_height = font.info.Ascent - font.info.Descent + font.info.LineGap;
        const scale = options.size.asPoints() / @as(f32, @floatFromInt(font.info.UnitsPerEm));

        if (first_run) {
            // Adjust starting position
            curr_y = font.info.Ascent * scale;
            first_run = false;
        }

        if ((run.Flags & c.KBTS_BREAK_FLAG_LINE_HARD) != 0) {
            curr_x = 0.0;
            curr_y += line_height * scale;
        }

        var opt_glyph: ?*c.kbts_glyph = null;
        while (c.kbts_GlyphIteratorNext(&run.Glyphs, &opt_glyph) != 0) {
            const glyph = opt_glyph orelse continue;

            if (glyph.Codepoint == '\n') {
                // Avoid rendering newline
                continue;
            }

            // TODO: Support vertical text
            const advance = @round(@as(f32, @floatFromInt(glyph.AdvanceX)) * scale);
            const next_x = curr_x + advance;
            // TODO: Use a soft line break
            if (next_x > options.max_line_length) {
                curr_x = 0.0;
                curr_y += line_height * scale;
            }

            const mod_x = std.math.modf(curr_x + @as(f32, @floatFromInt(glyph.OffsetX)) * scale);
            const mod_y = std.math.modf(curr_y + @as(f32, @floatFromInt(glyph.OffsetY)) * scale);
            try glyphs.append(library.allocator, .{
                .offset_x = @intFromFloat(mod_x.ipart),
                .offset_y = @intFromFloat(mod_y.ipart),
                .subpixel_x = @intFromFloat(mod_x.fpart * Library.ShapedGlyph.subpixel_resolution),
                .subpixel_y = @intFromFloat(mod_y.fpart * Library.ShapedGlyph.subpixel_resolution),
                .font = handle,
                .id = glyph.Id,
            });

            curr_x += advance;
        }
    }

    return glyphs.toOwnedSlice(library.allocator);
}

fn kbAllocator(userdata: ?*anyopaque, operation: ?*c.kbts_allocator_op) callconv(.c) void {
    const allocator: *std.mem.Allocator = @ptrCast(@alignCast(userdata));
    const op = operation orelse return;

    // Since the free operation does not provide a size, we have to store it inside the allocation
    const SizeInt = usize;
    switch (op.Kind) {
        c.KBTS_ALLOCATOR_OP_KIND_ALLOCATE => {
            const alloc_size = @sizeOf(SizeInt) + op.unnamed_0.Allocate.Size;
            if (allocator.alloc(u8, alloc_size)) |mem| {
                const size: *align(@alignOf(u8)) SizeInt = @ptrCast(mem.ptr);
                size.* = alloc_size;
                op.unnamed_0.Allocate.Pointer = mem.ptr + @sizeOf(SizeInt);
            } else |_| {
                op.unnamed_0.Allocate.Pointer = null;
            }
        },
        c.KBTS_ALLOCATOR_OP_KIND_FREE => {
            if (op.unnamed_0.Free.Pointer) |ptr| {
                const data: [*]const u8 = @as([*]const u8, @ptrCast(ptr)) - @sizeOf(SizeInt);
                const size: *align(@alignOf(u8)) const SizeInt = @ptrCast(data);
                const mem = data[0..size.*];
                allocator.free(mem);
            }
        },
        else => {},
    }
}

inline fn checkLoadFont(err: c.kbts_load_font_error) !void {
    if (err == c.KBTS_LOAD_FONT_ERROR_NONE) {
        @branchHint(.likely);
        return;
    }

    return switch (err) {
        c.KBTS_LOAD_FONT_ERROR_INVALID_FONT => error.InvalidFont,
        c.KBTS_LOAD_FONT_ERROR_OUT_OF_MEMORY => error.OutOfMemory,
        c.KBTS_LOAD_FONT_ERROR_COULD_NOT_OPEN_FILE => error.OpenFile,
        c.KBTS_LOAD_FONT_ERROR_READ_ERROR => error.ReadError,
        else => error.KbBackend,
    };
}
