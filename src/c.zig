const std = @import("std");
const builtin = @import("builtin");
const Zeichen = @import("lib.zig");

const log = std.log.scoped(.zeichen);

pub const zeichen_Library = *align(@alignOf(Zeichen)) opaque {};
pub const zeichen_Font = Zeichen.FontHandle;

pub const zeichen_Result = enum(u32) {
    ok = 0,

    out_of_memory = 1,
    initialize_backend = 2,
    invalid_font = 3,
    render_glyph = 4,
    shape_text = 5,

    pub fn fromError(err: Zeichen.Error) zeichen_Result {
        return switch (err) {
            error.OutOfMemory => .out_of_memory,
            error.InitializeBackend => .initialize_backend,
            error.InvalidFont => .invalid_font,
            error.RenderGlyph => .render_glyph,
            error.ShapeText => .shape_text,
        };
    }
};

// Since the free operation does not provide a size, we have to store it inside the allocation
const SizeInt = usize;

comptime {
    // Conditionally export certain functions, depending on backend support
    if (builtin.output_mode == .Lib and builtin.link_libc) {
        @export(&zeichen_malloc, .{ .name = "zeichen_malloc" });
        @export(&zeichen_free, .{ .name = "zeichen_free" });
        @export(&zeichen_init, .{ .name = "zeichen_init" });
        @export(&zeichen_deinit, .{ .name = "zeichen_deinit" });

        @export(&zeichen_load_font_from_memory, .{ .name = "zeichen_load_font_from_memory" });
        @export(&zeichen_unload_font, .{ .name = "zeichen_unload_font" });

        if (Zeichen.has_render_backend) {
            @export(&zeichen_render_glyph, .{ .name = "zeichen_render_glyph" });
            @export(&zeichen_free_glyph, .{ .name = "zeichen_free_glyph" });
        }
        if (Zeichen.has_shape_backend) {
            @export(&zeichen_shape_text_utf8, .{ .name = "zeichen_shape_text_utf8" });
            @export(&zeichen_free_shape, .{ .name = "zeichen_free_shape" });
        }
    }
}

pub fn zeichen_malloc(library: zeichen_Library, size: usize) callconv(.c) ?*anyopaque {
    const zeichen: *Zeichen = @ptrCast(library);

    const alloc_size = @sizeOf(SizeInt) + size;
    if (zeichen.allocator.alloc(u8, alloc_size)) |mem| {
        const size_ptr: *align(@alignOf(u8)) SizeInt = @ptrCast(mem.ptr);
        size_ptr.* = alloc_size;
        return mem.ptr + @sizeOf(SizeInt);
    } else |_| {
        return null;
    }
}

pub fn zeichen_free(library: zeichen_Library, pointer: ?*anyopaque) callconv(.c) void {
    const zeichen: *Zeichen = @ptrCast(library);

    if (pointer) |ptr| {
        const data: [*]const u8 = @as([*]const u8, @ptrCast(ptr)) - @sizeOf(SizeInt);
        const size_ptr: *align(@alignOf(u8)) const SizeInt = @ptrCast(data);
        const mem = data[0..size_ptr.*];
        zeichen.allocator.free(mem);
    }
}

pub fn zeichen_init(out_library: *zeichen_Library) callconv(.c) zeichen_Result {
    const zeichen = std.heap.c_allocator.create(Zeichen) catch |err| {
        log.err("Failed to allocate library handle: {t}", .{err});
        return .fromError(err);
    };

    zeichen.* = Zeichen.init(std.heap.c_allocator) catch |err| {
        log.err("Failed to initialize library: {t}", .{err});
        return .fromError(err);
    };

    out_library.* = @ptrCast(zeichen);
    return .ok;
}

pub fn zeichen_deinit(library: zeichen_Library) callconv(.c) void {
    const zeichen: *Zeichen = @ptrCast(library);

    zeichen.deinit();
    std.heap.c_allocator.destroy(zeichen);
}

pub fn zeichen_load_font_from_memory(library: zeichen_Library, out_font: *zeichen_Font, data: [*]const u8, len: usize) callconv(.c) zeichen_Result {
    const zeichen: *Zeichen = @ptrCast(library);
    const handle = zeichen.loadFont(.{ .data = data[0..len] }) catch |err| {
        log.err("Failed to load font from memory: {t}", .{err});
        return .fromError(err);
    };

    out_font.* = @bitCast(handle);
    return .ok;
}

pub fn zeichen_unload_font(library: zeichen_Library, font: zeichen_Font) callconv(.c) void {
    const zeichen: *Zeichen = @ptrCast(library);
    const handle: Zeichen.FontHandle = @bitCast(font);
    zeichen.unloadFont(handle);
}

pub const zeichen_GlyphOptions = Zeichen.GlyphOptions;
pub const zeichen_GlyphTexture = Zeichen.GlyphTexture;

pub fn zeichen_render_glyph(library: zeichen_Library, options: zeichen_GlyphOptions, out_texture: *zeichen_GlyphTexture) callconv(.c) zeichen_Result {
    const zeichen: *Zeichen = @ptrCast(library);
    const texture = zeichen.renderGlyph(options) catch |err| {
        log.err("Failed to load font from memory: {t}", .{err});
        return .fromError(err);
    };

    out_texture.* = texture;
    return .ok;
}

pub fn zeichen_free_glyph(library: zeichen_Library, texture: *const zeichen_GlyphTexture) callconv(.c) void {
    const zeichen: *Zeichen = @ptrCast(library);
    zeichen.freeGlyph(texture.*);
}

pub const zeichen_Orientation = Zeichen.Orientation;
pub const zeichen_ShapedGlyph = Zeichen.ShapedGlyph;

pub const zeichen_ShapeTextSegment = extern struct {
    /// The UTF-8 encoded text, which should be shaped.
    text: [*]const u8,
    /// Length of the text.
    text_len: usize,

    /// The fonts which should be used, ordered from fallback to preferred.
    fonts: [*]const zeichen_Font,
    /// Number of fonts.
    font_count: usize,

    /// The font size for the text, in points.
    size_pt: f32,
};

pub const zeichen_ShapeTextOptions = extern struct {
    /// Individual segments which represent make up the entire text.
    segments: [*]const zeichen_ShapeTextSegment,
    /// Number of segments.
    segment_count: usize,

    /// Maximum line length for the layed out text, before wrapping to the next line.
    /// Represents width in `.horizontal` and height in `.vertical` orientation mode.
    max_line_length: f32,

    /// Orientation for the text.
    orientation: zeichen_Orientation = .horizontal,
};

pub fn zeichen_shape_text_utf8(library: zeichen_Library, options: zeichen_ShapeTextOptions, out_glyphs: *[*]const zeichen_ShapedGlyph, out_count: *usize) callconv(.c) zeichen_Result {
    const zeichen: *Zeichen = @ptrCast(library);

    const segments = zeichen.allocator.alloc(Zeichen.ShapeTextSegment, options.segment_count) catch |err| {
        log.err("Failed to shape text: {t}", .{err});
        return .fromError(err);
    };
    defer zeichen.allocator.free(segments);

    for (segments, options.segments[0..options.segment_count]) |*out, in| {
        out.* = .{
            .text = in.text[0..in.text_len],
            .fonts = in.fonts[0..in.font_count],
            .size_pt = in.size_pt,
        };
    }

    const glyphs = zeichen.shapeTextUtf8(.{
        .segments = segments,
        .max_line_length = options.max_line_length,
        .orientation = options.orientation,
    }) catch |err| {
        log.err("Failed to shape text: {t}", .{err});
        return .fromError(err);
    };

    out_glyphs.* = glyphs.ptr;
    out_count.* = glyphs.len;
    return .ok;
}

pub fn zeichen_free_shape(library: zeichen_Library, glyphs: [*]const zeichen_ShapedGlyph, count: usize) callconv(.c) void {
    const zeichen: *Zeichen = @ptrCast(library);
    zeichen.freeShape(glyphs[0..count]);
}
