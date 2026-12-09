using System;
using System.Runtime.InteropServices;

file class ZeichenException(Zeichen.Result err) : Exception
{
    public override string Message => err.GetMessage();
}

public static unsafe partial class Zeichen {
    private const string LibraryName = "zeichen";

    public enum Result : uint
    {
        OK = 0,

        /// The system wasn't able to provide the requested memory.
        OutOfMemory = 1,
        /// A backend library failed to initialize.
        InitializeBackend = 2,
        /// The provided font could not be properly loaded/parsed.
        InvalidFont = 3,
        /// The requested glyph could not be rendered onto a texture.
        RenderGlyph = 4,
        /// The requested text could not be shaped into glyphs.
        ShapeText = 5,
    }

    /// Provides a human-readable message for the error type.
    public static string GetMessage(this Result result) => result switch
    {
        Result.OK => "OK",
        Result.OutOfMemory => "The system wasn't able to provide the requested memory.",
        Result.InitializeBackend => "A backend library failed to initialize.",
        Result.InvalidFont => "The provided font could not be properly loaded/parsed.",
        Result.RenderGlyph => "The requested glyph could not be rendered onto a texture.",
        Result.ShapeText => "The requested text could not be shaped into glyphs.",
        _ => "Unknown error",
    };

    /// Throws an exception if the operation wasn't successful.
    public static void ThrowIfError(this Result result)
    {
        if (result != Result.OK)
        {
            throw new ZeichenException(result);
        }
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct Font : IEquatable<Font>
    {
        private uint Handle;

        public static bool operator ==(Font lhs, Font rhs) => lhs.Handle == rhs.Handle;
        public static bool operator !=(Font lhs, Font rhs) => lhs.Handle != rhs.Handle;

        public bool Equals(Font other) => Handle == other.Handle;
        public override bool Equals(object? obj) => obj is Font other && Equals(other);
        public override int GetHashCode() => (int)Handle;
    }

    /// Initializes the library.
    [LibraryImport(LibraryName, EntryPoint = "zeichen_init")]
    public static partial Result Init(
        out IntPtr outLibrary
    );

    /// Deinitializes the library.
    [LibraryImport(LibraryName, EntryPoint = "zeichen_deinit")]
    public static partial void Deinit(
        IntPtr library
    );

    /// Load the font from an in-memory data stream.
    /// Memory must stay valid until `UnloadFont` is called.
    /// Supported font formats depend on the backing libraries.
    [LibraryImport(LibraryName, EntryPoint = "zeichen_load_font_from_memory")]
    public static partial Result LoadFontFromMemory(
        IntPtr library,
        out Font outFont,
        byte* data,
        nuint len
    );

    /// Unloads a previously loaded font.
    [LibraryImport(LibraryName, EntryPoint = "zeichen_unload_font")]
    public static partial void UnloadFont(
        IntPtr library,
        Font font
    );

    public const int SubpixelResolution = sizeof(byte) + 1;

    public enum GlyphRenderMode : byte
    {
        /// Monochrome black/white pixels.
        Monochrome = 0,

        /// Grayscale pixels.
        Grayscale = 1,

        /// Colored pixels. Required primarily for emoticons.
        Color = 2,

        /// Grayscale pixels.
        /// Assumes a horizontal RGB subpixel-layout.
        /// Resulting texture has 3-times the regular width, unless `OutputFormat` specifies otherwise.
        HorizontalSubpixel = 3,

        /// Grayscale pixels.
        /// Assumes a vertical RGB subpixel-layout.
        /// Resulting texture has 3-times the regular height, unless `OutputFormat` specifies otherwise.
        VerticalSubpixel = 4,
    }

    public enum GlyphOutputFormat : byte
    {
        /// Monochromatic bitmap with 8 pixels per byte, with the left-most pixel being the MSB.
        /// Stride per row is always `ceil(width / 8)` bytes.
        Monochrome_1BPP = 0,

        /// Grayscale bitmap with 1 pixel per byte.
        /// Stride per row is always `width` bytes.
        Grayscale_8BPP = 1,

        /// RGB bitmap with 3 bytes per pixel.
        /// When `RenderMode` is `Monochrome` or `Grayscale` or `VerticalSubpixel`, all 3 channels contain the same value.
        /// When `RenderMode` is `HorizontalSubpixel`, the 3 channels represent the 3 subpixel values.
        /// Stride per row is always `width * 3` bytes.
        RGB_24BPP = 2,

        /// RGBA bitmap with 4 bytes per pixel.
        /// When `render_mode` is `Monochrome` or `Grayscale` or `VerticalSubpixel`, all 4 channels will contain the same value.
        /// When `render_mode` is `HorizontalSubpixel`, the 3 color channels represent the 3 subpixel values.
        /// Stride per row is always `width * 4` bytes.
        RGBA_32BPP = 3,

        /// Premultiplied ARGB bitmap with 4 bytes per pixel.
        /// When `render_mode` is `Monochrome` or `Grayscale` or `VerticalSubpixel`, all 4 channels will contain the same value.
        /// When `render_mode` is `HorizontalSubpixel`, the 3 color channels represent the 3 subpixel values.
        /// Stride per row is always `width * 4` bytes.
        ARGB_PREMULTIPLIED_32BPP = 4,
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct GlyphOptions
    {
        /// The ID of the glyph within the font.
        public uint ID;

        /// The font which this glyph is using.
        public Font Font;

        /// The font size for the glyph, in points.
        public float PointSize;

        /// X subpixel-position, mapped linearly to a range from 0 to 1.
        public byte SubpixelX;

        /// Y subpixel-position, mapped linearly to a range from 0 to 1.
        public byte SubpixelY;

        /// Controls if the glyph is hinted before rendering.
        public byte Hinting;

        /// Determines how this glyph will be rendered.
        public GlyphRenderMode RenderMode;

        /// Determines how the resulting byte-buffer will be laid out.
        public GlyphOutputFormat OutputFormat;
    }

    public enum GlyphColorMode : byte
    {
        /// Linear color space with regular alpha blending.
        Linear = 0,
        /// Linear color space with per-component alpha blending.
        LinearSubpixel = 1,
        /// sRGB color space with regular alpha blending.
        sRGB = 2,
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct GlyphTexture
    {
        /// Width of the texture.
        public uint Width;

        /// Height of the texture.
        public uint Height;

        /// Signed X position offset for the texture.
        public sbyte OffsetX;

        /// Signed Y position offset for the texture.
        public sbyte OffsetY;

        /// Color mode which this glyph expects for rendering.
        public GlyphColorMode ColorMode;

        /// Data describing the texture, with the binary format depending on the `OutputFormat`.
        /// The pixels are laid out into height rows, with the stride depending on the `OutputFormat`.
        public byte* Data;

        /// Length of the texture data.
        public nuint DataLength;
    }

    /// Renders the given glyph to a buffer.
    /// The format of the output is based on the `render_mode` option.
    /// Must be freed with `freeGlyphTexture`.
    [LibraryImport(LibraryName, EntryPoint = "zeichen_render_glyph")]
    public static partial Result RenderGlyph(
        IntPtr library,
        GlyphOptions options,
        out GlyphTexture outTexture
    );

    /// Frees a previously rendered glyph.
    [LibraryImport(LibraryName, EntryPoint = "zeichen_free_glyph")]
    public static partial void FreeGlyph(
        IntPtr library,
        in GlyphTexture texture
    );

    public enum Orientation : byte
    {
        Horizontal = 0,
        Vertical = 1
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct ShapedGlyph
    {
        /// The ID of the glyph within the font.
        public uint ID;

        /// The font which this glyph is using.
        public Font Font;

        /// The font size for this glyph, in points.
        public float PointSize;

        /// X position of the glyph, with the top-left corner as the origin.
        public float PositionX;

        /// Y position of the glyph, with the top-left corner as the origin.
        public float PositionY;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct ShapeTextSegment
    {
        /// The UTF-8 encoded text, which should be shaped.
        public byte* Text;
        /// Length of the text.
        public nuint TextLength;

        /// The fonts which should be used, ordered from fallback to preferred.
        public Font* Fonts;
        /// Number of fonts.
        public nuint FontCount;

        /// The font size for the text, in points.
        public float PointSize;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct ShapeTextOptions
    {
        /// Individual segments which represent make up the entire text.
        public ShapeTextSegment* Segments;
        /// Number of segments.
        public nuint SegmentCount;

        /// Maximum line length for the layed out text, before wrapping to the next line.
        /// Represents width in `.horizontal` and height in `.vertical` orientation mode.
        public float MaxLineLength;

        /// Orientation for the text.
        public Orientation Orientation;
    }

    /// Shapes the given text with the provided options and provides a list of glyph positions.
    [LibraryImport(LibraryName, EntryPoint = "zeichen_shape_text_utf8")]
    public static partial Result ShapeTextUTF8(
        IntPtr library,
        ShapeTextOptions options,
        out ShapedGlyph* outGlyphs,
        out nuint out_count
    );

    /// Frees previously shaped glyphs.
    [LibraryImport(LibraryName, EntryPoint = "zeichen_free_shape")]
    public static partial void FreeShape(
        IntPtr library,
        ShapedGlyph* glyphs,
        nuint count
    );
}
