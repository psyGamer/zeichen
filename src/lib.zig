const std = @import("std");
const build_options = @import("build-options");

const log = std.log.scoped(.zeichen);

const enable_freetype = true; // TODO: Build options
const freetype = if (enable_freetype) @import("freetype.zig") else struct {};

const render_backend = freetype; // TODO: Build options

const std_options: std.Options = .{
    .log_level = build_options.log_level,
};

pub const Orientation = enum(u8) {
    horizontal,
    vertical,
};

pub const ShapedText = extern struct {
    glyphs: [*]const ShapedGlyph,
    glyph_count: usize,

    width: u32,
    height: u32,
};

pub const ShapedGlyph = extern struct {
    /// X-offset of the glyph from the top-left corner.
    x: u32,
    /// Y-offset of the glyph from the top-left corner.
    y: u32,

    texture: usize,
};

pub const ShapeTextOptions = extern struct {
    /// Maximum line length for the layed out text, before wrapping to the next line.
    /// Represents width in `.horizontal` and height in `.vertical` orientation mode.
    max_line_length: u32 = std.math.maxInt(u32),

    /// Orientation for the text.
    orientation: Orientation,
};

/// Initializes the library.
/// Returns `true` if everything was successful, otherwise `false`.
pub export fn zeichen_init() bool {
    if (enable_freetype) {
        freetype.init() catch |err| {
            log.err("Failed to initialize FreeType backend: {t}", .{err});
            return false;
        };
    }

    return true;
}
/// Deinitializes the library.
pub export fn zeichen_deinit() void {
    if (enable_freetype) {
        freetype.deinit();
    }
}

/// Shapes the given text with the provided options and provides a list of glyph positions.
pub export fn zeichen_shape_text_utf8(text: [*]const u8, text_len: usize, options: *const ShapeTextOptions) void {
    _ = options; // autofix
    _ = text; // autofix
    _ = text_len; // autofix
}
