const std = @import("std");
const c = @import("kb");
const Library = @import("../lib.zig");

pub const log_scope = .zeichen_kb;
pub const backend_error = error.KbTextShape;

const log = std.log.scoped(log_scope);

const Backend = @This();
const Error = Library.Error || error{KbTextShape};

pub const Font = struct {
    handle: c.kbts_font,
    info: c.kbts_font_info2_2,

    pub fn initFromData(_: Backend, library: *Library, data: []const u8) Error!Font {
        var font: Font = undefined;

        // TODO: Support face indices
        font.handle = c.kbts_FontFromMemory(@constCast(data.ptr), @intCast(data.len), 0, null, library);
        if (c.kbts_FontIsValid(&font.handle) == 0) {
            return error.InvalidFont;
        }

        font.info.Base.Size = @sizeOf(c.kbts_font_info2_2);
        c.kbts_GetFontInfo2(&font.handle, @ptrCast(&font.info));

        return font;
    }

    pub fn deinit(font: *Font, _: Backend) void {
        c.kbts_FreeFont(&font.handle);
    }
};

pub fn init(_: std.mem.Allocator) Error!Backend {
    log.info("Initialized kb_text_shape backend", .{});
    return .{};
}

pub fn deinit(_: Backend) void {
    log.info("Deinitialized kb_text_shape backend", .{});
}

pub fn shapeTextUtf8(_: *Backend, library: *Library, options: Library.ShapeTextOptions) Error![]const Library.ShapedGlyph {
    const context = c.kbts_CreateShapeContext(null, library);
    defer c.kbts_DestroyShapeContext(context);

    var glyphs: std.ArrayList(Library.ShapedGlyph) = .empty;
    defer glyphs.deinit(library.allocator);

    var lines: std.ArrayList(struct {
        start_idx: u32,
        end_idx: u32,

        ascent: f32,
        descent_gap: f32,
    }) = .empty;
    defer lines.deinit(library.allocator);

    var curr_distance: f32 = 0.0;
    var line_start_idx: usize = 0;
    var max_line_ascent: f32 = 0.0;
    var max_line_descent_gap: f32 = 0.0;

    for (options.segments) |segment| {
        // Load fonts
        for (segment.fonts) |handle| {
            const font = library.getBackendFont(handle, Backend);
            _ = c.kbts_ShapePushFont(context, @constCast(&font.handle));
        }
        defer for (segment.fonts) |_| {
            _ = c.kbts_ShapePopFont(context);
        };

        c.kbts_ShapeBegin(context, c.KBTS_DIRECTION_DONT_KNOW, c.KBTS_LANGUAGE_DONT_KNOW);
        c.kbts_ShapeUtf8(context, segment.text.ptr, @intCast(segment.text.len), c.KBTS_USER_ID_GENERATION_MODE_CODEPOINT_INDEX);
        c.kbts_ShapeEnd(context);

        var run: c.kbts_run = undefined;
        while (c.kbts_ShapeRun(context, &run) != 0) {
            const font: *Font, const handle = for (segment.fonts) |handle| {
                const font = library.getBackendFont(handle, Backend);
                if (run.Font == &font.handle) {
                    break .{ font, handle };
                }
            } else continue;

            const scale = segment.size_pt / @as(f32, @floatFromInt(font.info.UnitsPerEm));
            const ascent = font.info.Ascent * scale;
            const descent_gap = (font.info.LineGap - font.info.Descent) * scale;

            if ((run.Flags & c.KBTS_BREAK_FLAG_LINE_HARD) != 0) {
                try lines.append(library.allocator, .{
                    .start_idx = @intCast(line_start_idx),
                    .end_idx = @intCast(glyphs.items.len),
                    .ascent = max_line_ascent,
                    .descent_gap = max_line_descent_gap,
                });

                curr_distance = 0.0;
                line_start_idx = glyphs.items.len;
                max_line_ascent = 0.0;
                max_line_descent_gap = 0.0;
            }

            var opt_glyph: ?*c.kbts_glyph = null;
            while (c.kbts_GlyphIteratorNext(&run.Glyphs, &opt_glyph) != 0) {
                const glyph = opt_glyph orelse continue;
                if (glyph.Codepoint == '\n') {
                    // Avoid rendering newline
                    continue;
                }

                // TODO: Support vertical text
                const advance = @as(f32, @floatFromInt(glyph.AdvanceX)) * scale;
                const next_x = curr_distance + advance;
                // TODO: Use a soft line break
                if (next_x > options.max_line_length) {
                    try lines.append(library.allocator, .{
                        .start_idx = @intCast(line_start_idx),
                        .end_idx = @intCast(glyphs.items.len),
                        .ascent = max_line_ascent,
                        .descent_gap = max_line_descent_gap,
                    });

                    curr_distance = 0.0;
                    line_start_idx = glyphs.items.len;
                    max_line_ascent = 0.0;
                    max_line_descent_gap = 0.0;
                }

                try glyphs.append(library.allocator, .{
                    .id = glyph.Id,
                    .font = handle,
                    .size_pt = segment.size_pt,
                    .position_x = curr_distance + @as(f32, @floatFromInt(glyph.OffsetX)) * scale,
                    .position_y = @as(f32, @floatFromInt(glyph.OffsetY)) * scale,
                });

                curr_distance += advance;
                max_line_ascent = @max(max_line_ascent, ascent);
                max_line_descent_gap = @max(max_line_descent_gap, descent_gap);
            }
        }
    }

    try lines.append(library.allocator, .{
        .start_idx = @intCast(line_start_idx),
        .end_idx = @intCast(glyphs.items.len),
        .ascent = max_line_ascent,
        .descent_gap = max_line_descent_gap,
    });

    var curr_line: f32 = 0.0;
    const line_spacing: f32 = 1.0; // TODO: Configure
    for (lines.items) |line| {
        curr_line += line.ascent * line_spacing;

        for (glyphs.items[line.start_idx..line.end_idx]) |*glyph| {
            glyph.position_y += curr_line;
        }

        curr_line += line.descent_gap * line_spacing;
    }

    return glyphs.toOwnedSlice(library.allocator);
}

pub fn freeShape(_: *Backend, library: *Library, glyphs: []const Library.ShapedGlyph) void {
    library.allocator.free(glyphs);
}
