const std = @import("std");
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

pub export fn zeichen_init(out_library: *zeichen_Library) zeichen_Result {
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

pub export fn zeichen_deinit(library: zeichen_Library) void {
    const zeichen: *Zeichen = @ptrCast(library);

    zeichen.deinit();
    std.heap.c_allocator.destroy(zeichen);
}

pub export fn zeichen_load_font_from_memory(library: zeichen_Library, out_font: *zeichen_Font, data: [*]const u8, len: usize) zeichen_Result {
    const zeichen: *Zeichen = @ptrCast(library);
    const handle = zeichen.loadFont(.{ .data = data[0..len] }) catch |err| {
        log.err("Failed to load font from memory: {t}", .{err});
        return .fromError(err);
    };

    out_font.* = @bitCast(handle);
    return .ok;
}

pub export fn zeichen_unload_font(library: zeichen_Library, font: zeichen_Font) void {
    const zeichen: *Zeichen = @ptrCast(library);
    const handle: Zeichen.FontHandle = @bitCast(font);
    zeichen.unloadFont(handle);
}

pub const zeichen_GlyphOptions = Zeichen.GlyphOptions;
pub const zeichen_GlyphTexture = Zeichen.GlyphTexture;

pub export fn zeichen_render_glyph(library: zeichen_Library, options: zeichen_GlyphOptions, out_texture: *zeichen_GlyphTexture) zeichen_Result {
    const zeichen: *Zeichen = @ptrCast(library);
    const texture = zeichen.renderGlyph(options) catch |err| {
        log.err("Failed to load font from memory: {t}", .{err});
        return .fromError(err);
    };

    out_texture.* = texture;
    return .ok;
}

pub export fn zeichen_free_glyph(library: zeichen_Library, texture: *const zeichen_GlyphTexture) void {
    const zeichen: *Zeichen = @ptrCast(library);
    zeichen.freeGlyph(texture.*);
}

pub const zeichen_Orientation = Zeichen.Orientation;
pub const zeichen_ShapedGlyph = Zeichen.ShapedGlyph;

pub const zeichen_ShapeTextOptions = extern struct {
    /// The UTF-8 encoded text, which should be shaped.
    text: [*]const u8,
    text_len: usize,

    /// The font size for the text, in points.
    size_pt: f32,

    /// The fonts which should be used, ordered from fallback to preferred.
    fonts: [*]const zeichen_Font,
    font_count: usize,

    /// Maximum line length for the layed out text, before wrapping to the next line.
    /// Represents width in `.horizontal` and height in `.vertical` orientation mode.
    max_line_length: f32,

    /// Orientation for the text.
    orientation: zeichen_Orientation = .horizontal,
};

pub export fn zeichen_shape_text_utf8(library: zeichen_Library, options: zeichen_ShapeTextOptions, out_glyphs: *[*]const zeichen_ShapedGlyph, out_count: *usize) zeichen_Result {
    const zeichen: *Zeichen = @ptrCast(library);
    const glyphs = zeichen.shapeTextUtf8(.{
        .text = options.text[0..options.text_len],
        .size_pt = options.size_pt,
        .fonts = options.fonts[0..options.font_count],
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

pub export fn zeichen_free_shape(library: zeichen_Library, glyphs: [*]const zeichen_ShapedGlyph, count: usize) void {
    const zeichen: *Zeichen = @ptrCast(library);
    zeichen.freeShape(glyphs[0..count]);
}
