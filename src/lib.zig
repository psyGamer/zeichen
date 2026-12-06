const std = @import("std");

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

/// Shapes the given text with the provided options and provides a list of glyph positions.
pub export fn zeichen_shape_text_utf8(text: [*]const u8, text_len: usize, options: *const ShapeTextOptions) ShapedText {
    _ = options; // autofix
    _ = text; // autofix
    _ = text_len; // autofix
}
