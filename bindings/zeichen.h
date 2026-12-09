
#ifndef ZEICHEN_H
#define ZEICHEN_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct zeichen_LibraryImpl *zeichen_Library;
typedef uint32_t zeichen_Font;

typedef enum zeichen_Result {
    ZEICHEN_RESULT_OK = 0,

    /// The system wasn't able to provide the requested memory.
    ZEICHEN_RESULT_OUT_OF_MEMORY = 1,
    /// A backend library failed to initialize.
    ZEICHEN_RESULT_INITIALIZE_BACKEND = 2,
    /// The provided font could not be properly loaded/parsed.
    ZEICHEN_RESULT_INVALID_FONT = 3,
    /// The requested glyph could not be rendered onto a texture.
    ZEICHEN_RESULT_RENDER_GLYPH = 4,
    /// The requested text could not be shaped into glyphs.
    ZEICHEN_RESULT_SHAPE_TEXT = 5
} zeichen_Result;

/// Initializes the library.
zeichen_Result zeichen_init(
    zeichen_Library *out_library
);

/// Deinitializes the library.
void zeichen_deinit(
    zeichen_Library library
);

/// Load the font from an in-memory data stream.
/// Memory must stay valid until `zeichen_unload_font` is called.
/// Supported font formats depend on the backing libraries.
zeichen_Result zeichen_load_font_from_memory(
    zeichen_Library library,
    zeichen_Font *out_font,
    const uint8_t *data,
    size_t len
);

/// Unloads a previously loaded font.
void zeichen_unload_font(
    zeichen_Library library,
    zeichen_Font font
);

#define ZEICHEN_SUBPIXEL_RESOLUTION (sizeof(uint8_t) + 1)

typedef uint8_t zeichen_GlyphRenderMode;
enum {
    /// Monochrome black/white pixels.
    ZEICHEN_GLYPH_RENDER_MODE_MONOCHROME = 0,

    /// Grayscale pixels.
    ZEICHEN_GLYPH_RENDER_MODE_GRAYSCALE = 1,

    /// Colored pixels. Required primarily for emoticons.
    ZEICHEN_GLYPH_RENDER_MODE_COLOR = 2,

    /// Grayscale pixels.
    /// Assumes a horizontal RGB subpixel-layout.
    /// Resulting texture has 3-times the regular width, unless `output_format` specifies otherwise.
    ZEICHEN_GLYPH_RENDER_MODE_HORIZONTAL_SUBPIXEL = 3,

    /// Grayscale pixels.
    /// Assumes a vertical RGB subpixel-layout.
    /// Resulting texture has 3-times the regular height, unless `output_format` specifies otherwise.
    ZEICHEN_GLYPH_RENDER_MODE_VERTICAL_SUBPIXEL = 4,
};

typedef uint8_t zeichen_GlyphOutputFormat;
enum {
    /// Monochromatic bitmap with 8 pixels per byte, with the left-most pixel being the MSB.
    /// Stride per row is always `ceil(width / 8)` bytes.
    ZEICHEN_GLYPH_OUTPUT_FORMAT_MONOCHROME_1BPP = 0,

    /// Grayscale bitmap with 1 pixel per byte.
    /// Stride per row is always `width` bytes.
    ZEICHEN_GLYPH_OUTPUT_FORMAT_GRAYSCALE_8BPP = 1,

    /// RGB bitmap with 3 bytes per pixel.
    /// When `render_mode` is `MONOCHROME`, `GRAYSCALE`, or `VERTICAL_SUBPIXEL`, all 3 channels contain the same value.
    /// When `render_mode` is `HORIZONTAL_SUBPIXEL`, the 3 channels represent the 3 subpixel values.
    /// Stride per row is always `width * 3` bytes.
    ZEICHEN_GLYPH_OUTPUT_FORMAT_RGB_24BPP = 2,

    /// RGBA bitmap with 4 bytes per pixel.
    /// When `render_mode` is `MONOCHROME` or `GRAYSCALE` or `VERTICAL_SUBPIXEL`, all 4 channels will contain the same value.
    /// When `render_mode` is `HORIZONTAL_SUBPIXEL`, the 3 color channels represent the 3 subpixel values.
    /// Stride per row is always `width * 4` bytes.
    ZEICHEN_GLYPH_OUTPUT_FORMAT_RGBA_32BPP = 3,

    /// Premultiplied ARGB bitmap with 4 bytes per pixel.
    /// When `render_mode` is `MONOCHROME` or `GRAYSCALE` or `VERTICAL_SUBPIXEL`, all 4 channels will contain the same value.
    /// When `render_mode` is `HORIZONTAL_SUBPIXEL`, the 3 color channels represent the 3 subpixel values.
    /// Stride per row is always `width * 4` bytes.
    ZEICHEN_GLYPH_OUTPUT_FORMAT_ARGB_PREMULTIPLIED_32BPP = 4,
};

typedef struct zeichen_GlyphOptions {
    /// The ID of the glyph within the font.
    uint32_t id;

    /// The font which this glyph is using.
    zeichen_Font font;

    /// The font size for the glyph, in points.
    float size_pt;

    /// X subpixel-position, mapped linearly to a range from 0 to 1.
    uint8_t subpixel_x;

    /// Y subpixel-position, mapped linearly to a range from 0 to 1.
    uint8_t subpixel_y;

    /// Controls if the glyph is hinted before rendering.
    bool hinting;

    /// Determines how this glyph will be rendered.
    zeichen_GlyphRenderMode render_mode;

    /// Determines how the resulting byte-buffer will be laid out.
    zeichen_GlyphOutputFormat output_format;
} zeichen_GlyphOptions;

typedef uint8_t zeichen_GlyphColorMode;
enum {
    /// Linear color space with regular alpha blending.
    ZEICHEN_GLYPH_COLOR_MODE_LINEAR = 0,
    /// Linear color space with per-component alpha blending.
    ZEICHEN_GLYPH_COLOR_MODE_LINEAR_SUBPIXEL = 1,
    /// sRGB color space with regular alpha blending.
    ZEICHEN_GLYPH_COLOR_MODE_SRGB = 2,
};

typedef struct zeichen_GlyphTexture {
    /// Width of the texture.
    uint32_t width;

    /// Height of the texture.
    uint32_t height;

    /// Signed X position offset for the texture.
    int8_t offset_x;

    /// Signed Y position offset for the texture.
    int8_t offset_y;

    /// Color mode which this glyph expects for rendering.
    zeichen_GlyphColorMode color_mode;

    /// Data describing the texture, with the binary format depending on the `output_format`.
    /// The pixels are laid out into height rows, with the stride depending on the `output_format`.
    const uint8_t *data;

    /// Length of the texture data.
    size_t data_len;
} zeichen_GlyphTexture;

/// Renders the given glyph to a buffer.
/// The format of the output is based on the `render_mode` option.
/// Must be freed with `freeGlyphTexture`.
zeichen_Result zeichen_render_glyph(
    zeichen_Library library,
    zeichen_GlyphOptions options,
    zeichen_GlyphTexture *out_texture
);

/// Frees a previously rendered glyph.
void zeichen_free_glyph(
    zeichen_Library library,
    const zeichen_GlyphTexture *texture
);

typedef uint8_t zeichen_Orientation;
enum {
    ZEICHEN_ORIENTATION_HORIZONTAL = 0,
    ZEICHEN_ORIENTATION_VERTICAL = 1
};

typedef struct zeichen_ShapedGlyph {
    /// The ID of the glyph within the font.
    uint32_t id;

    /// The font which this glyph is using.
    zeichen_Font font;

    /// The font size for this glyph, in points.
    float size_pt;

    /// X position of the glyph, with the top-left corner as the origin.
    float position_x;

    /// Y position of the glyph, with the top-left corner as the origin.
    float position_y;
} zeichen_ShapedGlyph;

typedef struct zeichen_ShapeTextSegment {
    /// The UTF-8 encoded text, which should be shaped.
    const uint8_t *text;
    /// Length of the text.
    size_t text_len;

    /// The fonts which should be used, ordered from fallback to preferred.
    const zeichen_Font *fonts;
    /// Number of fonts.
    size_t font_count;

    /// The font size for the text, in points.
    float size_pt;
} zeichen_ShapeTextSegment;

typedef struct zeichen_ShapeTextOptions {
    /// Individual segments which represent make up the entire text.
    const zeichen_ShapeTextSegment *segments;
    /// Number of segments.
    size_t segment_count;
    
    /// Maximum line length for the layed out text, before wrapping to the next line.
    /// Represents width in `.horizontal` and height in `.vertical` orientation mode.
    float max_line_length;

    /// Orientation for the text.
    zeichen_Orientation orientation;
} zeichen_ShapeTextOptions;

/// Shapes the given text with the provided options and provides a list of glyph positions.
zeichen_Result zeichen_shape_text_utf8(
    zeichen_Library library,
    zeichen_ShapeTextOptions options,
    const zeichen_ShapedGlyph **out_glyphs,
    size_t *out_count
);
    
/// Frees previously shaped glyphs.
void zeichen_free_shape(
    zeichen_Library library,
    const zeichen_ShapedGlyph *glyphs,
    size_t count
);

#ifdef __cplusplus
}
#endif

#endif /* ZEICHEN_H */

