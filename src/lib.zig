const std = @import("std");
const build_options = @import("build-options");

const Pool = @import("pool.zig").Pool;

comptime {
    // Force exports to be evaluated
    _ = @import("c.zig");
}

const log_scope = .zeichen;
const log = std.log.scoped(log_scope);

const Library = @This();

/// Backend which is responsible for interacting with the system.
const SystemBackend = switch (build_options.system_backend) {
    .none => void,
};
const has_system_backend = SystemBackend != void;

/// Backend which is responsible for rendering glyphs.
const RenderBackend = switch (build_options.render_backend) {
    .none => void,
    .freetype => @import("backend/freetype.zig"),
};
const has_render_backend = RenderBackend != void;

/// Backend which is responsible for shaping text.
const ShapeBackend = switch (build_options.shape_backend) {
    .none => void,
    .kb => @import("backend/kb.zig"),
};
const has_shape_backend = ShapeBackend != void;

/// Rendering and shaping are both handles by the same backend.
const share_render_shape = RenderBackend == ShapeBackend and RenderBackend != void and ShapeBackend != void;
const RenderShapeBackend = if (share_render_shape) RenderBackend else void;

/// List of all log scopes used by the library
pub const log_scopes: []const @EnumLiteral() = b: {
    var scopes: []const @EnumLiteral() = &.{log_scope};

    if (has_system_backend and @hasDecl(SystemBackend, "log_scope")) {
        scopes = scopes ++ .{SystemBackend.log_scope};
    }
    if (has_render_backend and @hasDecl(RenderBackend, "log_scope")) {
        scopes = scopes ++ .{RenderBackend.log_scope};
    }
    if (has_shape_backend and @hasDecl(ShapeBackend, "log_scope")) {
        scopes = scopes ++ .{ShapeBackend.log_scope};
    }

    break :b scopes;
};
/// List of all log scopes with the configured log level
pub const log_scope_levels: []const std.log.ScopeLevel = b: {
    var scope_levels: []const std.log.ScopeLevel = &.{};

    for (log_scopes) |scope| {
        const scope_level: std.log.ScopeLevel = .{ .scope = scope, .level = std_options.log_level };
        scope_levels = scope_levels ++ .{scope_level};
    }

    break :b scope_levels;
};

pub const std_options: std.Options = .{
    .log_level = switch (build_options.log_level) {
        .err => .err,
        .warn => .warn,
        .info => .info,
        .debug => .debug,
    },
};

const Backends = if (share_render_shape)
    struct {
        system: SystemBackend,
        render_shape: RenderShapeBackend,

        pub fn init(allocator: std.mem.Allocator) !Backends {
            var system = if (has_system_backend) try .init(allocator) else {};
            errdefer if (has_system_backend) system.deinit();

            var render_shape: RenderShapeBackend = .init(allocator);
            errdefer render_shape.deinit();

            return .{ .system = system, .render_shape = render_shape };
        }
        pub fn deinit(backends: *Backends) void {
            if (has_system_backend) backends.system.deinit();
            backends.render_shape.deinit();
        }
    }
else
    struct {
        system: SystemBackend,
        render: RenderBackend,
        shape: ShapeBackend,

        pub fn init(allocator: std.mem.Allocator) !Backends {
            var system: SystemBackend = if (has_system_backend) try .init(allocator) else {};
            errdefer if (has_system_backend) system.deinit();

            var render: RenderBackend = if (has_render_backend) try .init(allocator) else {};
            errdefer if (has_render_backend) render.deinit();

            var shape: ShapeBackend = if (has_shape_backend) try .init(allocator) else {};
            errdefer if (has_shape_backend) shape.deinit();

            return .{ .system = system, .render = render, .shape = shape };
        }
        pub fn deinit(backends: *Backends) void {
            if (has_system_backend) backends.system.deinit();
            if (has_render_backend) backends.render.deinit();
            if (has_shape_backend) backends.shape.deinit();
        }
    };

const BackendFont = if (share_render_shape)
    struct {
        const RenderShapeFont = if (@hasDecl(RenderShapeBackend, "Font")) RenderShapeBackend.Font else void;

        render_shape: RenderShapeFont,

        pub fn getRender(font: *BackendFont) *RenderShapeFont {
            return &font.render_shape;
        }
        pub fn getShape(font: *BackendFont) *RenderShapeFont {
            return &font.render_shape;
        }
    }
else
    struct {
        const RenderFont = if (@hasDecl(RenderBackend, "Font")) RenderBackend.Font else void;
        const ShapeFont = if (@hasDecl(ShapeBackend, "Font")) ShapeBackend.Font else void;

        render: RenderFont,
        shape: ShapeFont,

        pub fn getRender(font: *BackendFont) *RenderFont {
            return &font.render;
        }
        pub fn getShape(font: *BackendFont) *ShapeFont {
            return &font.shape;
        }
    };

const FontPool = Pool(BackendFont);
pub const FontHandle = FontPool.Handle;

allocator: std.mem.Allocator,
backends: Backends,
font_pool: FontPool,

/// Type used for linearly mapping fraction subpixels
pub const SubpixelInt = u8;
pub const subpixel_resolution = std.math.maxInt(SubpixelInt) + 1;

pub const InitOptions = struct {
    /// Allocator used for all allocations within the library.
    /// External dependency libraries might use their own allocator.
    allocator: std.mem.Allocator,
};

/// Initializes the library.
pub fn init(options: InitOptions) !Library {
    const backends: Backends = try .init(options.allocator);
    errdefer backends.deinit();

    return .{
        .allocator = options.allocator,
        .backends = backends,
        .font_pool = .empty,
    };
}
/// Deinitializes the library.
pub fn deinit(library: *Library) void {
    library.backends.deinit();

    var font_iter = library.font_pool.handleIterator();
    while (font_iter.next()) |font| {
        unloadFont(library, font);
    }
    library.font_pool.deinit(library.allocator);

    library.* = undefined;
}

/// Loads the font from the binary data.
/// Supported font formats depend on the backing libraries.
pub fn loadFontFromData(library: *Library, data: []const u8) !FontHandle {
    const backend_font: BackendFont = get_font: {
        if (share_render_shape) {
            var render_shape_font: RenderShapeBackend.Font = try .initFromData(library.backends.render_shape, data);
            errdefer render_shape_font.deinit(library.backends.render_shape);

            break :get_font .{
                .render_shape = render_shape_font,
            };
        } else {
            var render_font: RenderBackend.Font = if (has_render_backend) try .initFromData(library.backends.render, data) else {};
            errdefer if (has_render_backend) render_font.deinit(library.backends.render);

            var shape_font: ShapeBackend.Font = if (has_shape_backend) try .initFromData(library.backends.shape, data) else {};
            errdefer if (has_shape_backend) shape_font.deinit(library.backends.shape);

            break :get_font .{
                .render = render_font,
                .shape = shape_font,
            };
        }
    };

    return try library.font_pool.allocate(library.allocator, backend_font);
}

/// Unloads a previously loaded font.
pub fn unloadFont(library: *Library, handle: FontHandle) void {
    const backend_font = library.font_pool.getPtr(handle);

    if (share_render_shape) {
        backend_font.render_shape.deinit(library.backends.render_shape);
    } else {
        backend_font.render.deinit(library.backends.render);
        backend_font.shape.deinit(library.backends.shape);
    }

    library.font_pool.free(handle);
}

pub const GlyphOptions = struct {
    /// The ID of the glyph within the font.
    id: u32,
    /// The font which this glyph is using.
    font: FontHandle,
    /// The font size for the glyph.
    size: FontSize,

    /// X subpixel-position, mapped linearly to a range from 0 to 1.
    subpixel_x: SubpixelInt,
    /// Y subpixel-position, mapped linearly to a range from 0 to 1.
    subpixel_y: SubpixelInt,

    /// Controls if the glyph is hinted before rendering.
    hinting: bool = true,

    /// Determines how this glyph will be rendered
    render_mode: enum {
        /// Monochrome black/white pixels.
        monochrome,
        /// Grayscale pixels.
        grayscale,
        /// Colored pixels. Required primarily for emoticons.
        color,
        /// Grayscale pixels.
        /// Assumes a horizontal RGB subpixel-layout.
        /// Resulting texture has 3-times the regular width, unless `output_format` specifies otherwise.
        horizontal_subpixel,
        /// Grayscale pixels.
        /// Assumes a vertical RGB subpixel-layout.
        /// Resulting texture has 3-times the regular height, unless `output_format` specifies otherwise.
        vertical_subpixel,
    } = .grayscale,

    /// Determines how the resulting byte-buffer will be layed out.
    output_format: enum {
        /// Monochromatic bitmap with 8 pixels per byte, with the left-most pixel being the MSB.
        /// Stride per row is always `@divCeil(width, 8)` bytes.
        monochrome_1bpp,
        /// Grayscale bitmap with 1 pixel per byte.
        /// Stride per row is always `width` bytes.
        grayscale_8bpp,
        /// RGB bitmap with 3 bytes per pixel.
        /// When `render_mode` is `.monochrome` or `.grayscale` or `.vertical_subpixel`, all 3 channels will contain the same value.
        /// When `render_mode` is `.horizontal_subpixel`, the 3 channels represent the 3 subpixel values
        /// Stride per row is always `width * 3` bytes.
        rgb_24bpp,
        /// RGBA bitmap with 4 bytes per pixel.
        /// When `render_mode` is `.monochrome` or `.grayscale` or `.vertical_subpixel`, all 3 channels will contain the same value.
        /// When `render_mode` is `.horizontal_subpixel`, the 3 channels represent the 3 subpixel values
        /// Stride per row is always `width * 4` bytes.
        rgba_32bpp,
    } = .rgb_24bpp,
};

pub const GlyphTexture = struct {
    /// Width of the texture.
    width: u32,
    /// Height of the texture.
    height: u32,

    /// Data describing the texture, with the binary format depending on the `output_format`.
    /// The pixels are layed out into `height` rows, with the stride depending on the `output_format`.
    /// Each pixel represents a coverage value from 0% to 100%,
    /// meaning the application must transform the value into sRGB color space.
    data: []const u8,
};

/// Renders the given glyph to a buffer.
/// The format of the output is based on the `.render_mode` option.
/// Must be freed with `freeGlyphTexture`.
pub fn renderGlyphTexture(library: *Library, options: GlyphOptions) !GlyphTexture {
    if (!@hasDecl(RenderBackend, "renderGlyph")) {
        return error.NotSupportedByBackend;
    }

    return library.getRenderBackend().renderGlyph(library, options);
}

pub fn freeGlyphTexture(library: *Library, texture: GlyphTexture) void {
    if (!@hasDecl(RenderBackend, "freeGlyph")) {
        return error.NotSupportedByBackend;
    }

    return library.getRenderBackend().freeGlyph(library, texture);
}

pub const Orientation = enum(u8) {
    horizontal,
    vertical,
};

pub const ShapedGlyph = extern struct {
    /// The ID of the glyph within the font.
    id: u32,
    /// The font which this glyph is using.
    font: FontHandle,

    /// X offset of the glyph from the top-left corner.
    offset_x: u16,
    /// Y offset of the glyph from the top-left corner.
    offset_y: u16,

    /// X subpixel-position, mapped linearly to a range from 0 to 1.
    subpixel_x: SubpixelInt,
    /// Y subpixel-position, mapped linearly to a range from 0 to 1.
    subpixel_y: SubpixelInt,
};

pub const FontSize = union(enum) {
    /// Height of the font in pixels.
    pixels: u32,
    /// Height of the font in points.
    points: f32,

    /// Conversion factor for converting font points into pixels.
    pub const points_to_pixels = 4.0 / 3.0;
    /// Conversion factor for converting pixels into font points.
    pub const pixels_to_points = 3.0 / 4.0;

    pub fn asPixels(size: FontSize) u32 {
        return switch (size) {
            .pixels => |px| px,
            .points => |pt| @round(pt * points_to_pixels),
        };
    }
    pub fn asPoints(size: FontSize) f32 {
        return switch (size) {
            .pixels => |px| @as(f32, @floatFromInt(px)) * pixels_to_points,
            .points => |pt| pt,
        };
    }
};

pub const ShapeTextOptions = struct {
    /// The UTF-8 encoded text, which should be shaped.
    text: []const u8,

    /// The font size for the text.
    size: FontSize,

    /// The fonts which should be used, ordered from fallback to preferred.
    fonts: []const FontHandle,

    /// Maximum line length for the layed out text, before wrapping to the next line.
    /// Represents width in `.horizontal` and height in `.vertical` orientation mode.
    max_line_length: f32 = std.math.floatMax(f32),

    /// Orientation for the text.
    orientation: Orientation = .horizontal,
};

/// Shapes the given text with the provided options and provides a list of glyph positions.
pub fn shapeTextUtf8(library: *Library, options: ShapeTextOptions) ![]const ShapedGlyph {
    if (!@hasDecl(ShapeBackend, "shapeTextUtf8")) {
        return error.NotSupportedByBackend;
    }

    return library.getShapeBackend().shapeTextUtf8(library, options);
}

fn getSystemBackend(library: *Library) *SystemBackend {
    return &library.backends.system;
}
fn getRenderBackend(library: *Library) *RenderBackend {
    return if (share_render_shape)
        &library.backends.render_shape
    else
        &library.backends.render;
}
fn getShapeBackend(library: *Library) *ShapeBackend {
    return if (share_render_shape)
        &library.backends.render_shape
    else
        &library.backends.shape;
}
