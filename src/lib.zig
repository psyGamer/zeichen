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
pub const has_system_backend = SystemBackend != void;

/// Backend which is responsible for rendering glyphs.
const RenderBackend = switch (build_options.render_backend) {
    .none => void,
    .freetype => @import("backend/freetype.zig"),
};
pub const has_render_backend = RenderBackend != void;

/// Backend which is responsible for shaping text.
const ShapeBackend = switch (build_options.shape_backend) {
    .none => void,
    .kb => @import("backend/kb.zig"),
};
pub const has_shape_backend = ShapeBackend != void;

/// Rendering and shaping are both handles by the same backend.
const share_render_shape = RenderBackend == ShapeBackend and RenderBackend != void and ShapeBackend != void;
const RenderShapeBackend = if (share_render_shape) RenderBackend else void;

/// List of all supported backends
pub const backend_types: []const type = b: {
    var backends: []const type = &.{};

    if (has_system_backend) {
        backends = backends ++ .{SystemBackend};
    }
    if (has_render_backend and RenderBackend != SystemBackend) {
        backends = backends ++ .{RenderBackend};
    }
    if (has_shape_backend and ShapeBackend != SystemBackend and ShapeBackend != RenderBackend) {
        backends = backends ++ .{ShapeBackend};
    }

    break :b backends;
};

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

const Backends = @Tuple(backend_types);

fn getBackendIndex(comptime T: type) comptime_int {
    for (backend_types, 0..) |Backend, idx| {
        if (T == Backend)
            return idx;
    }

    @compileError("Unknown backend type: " ++ @typeName(T));
}

const backend_font_indices = b: {
    var indices: []const comptime_int = &.{};
    for (backend_types, 0..) |Backend, idx| {
        if (@hasDecl(Backend, "Font")) {
            indices = indices ++ .{idx};
        }
    }
    break :b indices;
};
const backend_font_types = b: {
    var types: []const type = &.{};
    for (backend_font_indices) |backend_idx| {
        types = types ++ .{backend_types[backend_idx].Font};
    }
    break :b types;
};
const BackendFonts = @Tuple(backend_font_types);
const FontPool = Pool(BackendFonts);
pub const FontHandle = FontPool.Handle;

allocator: std.mem.Allocator,
backends: Backends,
font_pool: FontPool,

pub const Error = std.mem.Allocator.Error || error{
    /// A backend library failed to initialize.
    InitializeBackend,
    /// The provided font could not be properly loaded/parsed.
    InvalidFont,
    /// The requested glyph could not be rendered onto a texture.
    RenderGlyph,
    /// The requested text could not be shaped into glyphs.
    ShapeText,
};

/// Initializes the library.
pub fn init(allocator: std.mem.Allocator) Error!Library {
    var backends: Backends = undefined;
    inline for (&backends, backend_types, 0..) |*backend, Backend, idx| {
        errdefer inline for (&backends, 0..) |*other_backend, other_idx| {
            if (other_idx < idx) {
                other_backend.deinit();
            }
        };

        backend.* = Backend.init(allocator) catch |err| switch (err) {
            Backend.backend_error => return error.InitializeBackend,
            else => |e| return e,
        };
    }
    errdefer inline for (backends) |backend| {
        backend.deinit();
    };

    return .{
        .allocator = allocator,
        .backends = backends,
        .font_pool = .empty,
    };
}
/// Deinitializes the library.
pub fn deinit(library: *Library) void {
    inline for (&library.backends) |*backend| {
        backend.deinit();
    }

    var font_iter = library.font_pool.handleIterator();
    while (font_iter.next()) |font| {
        unloadFont(library, font);
    }
    library.font_pool.deinit(library.allocator);

    library.* = undefined;
}

pub const FontOptions = union(enum) {
    /// Load the font from an in-memory data stream.
    /// Memory must stay valid until `unloadFont` is called.
    data: []const u8,
};

/// Loads the font from the provided data source.
/// Supported font formats depend on the backing libraries.
pub fn loadFont(library: *Library, options: FontOptions) Error!FontHandle {
    const data = options.data; // TODO: Support other sources

    var backend_fonts: BackendFonts = undefined;
    inline for (&backend_fonts, backend_font_types, backend_font_indices, 0..) |*font, BackendFont, backend_idx, font_idx| {
        errdefer inline for (&backend_fonts, backend_font_indices, 0..) |*other_font, other_backend_idx, other_font_idx| {
            if (other_font_idx < font_idx) {
                other_font.deinit(library.backends[other_backend_idx]);
            }
        };

        font.* = BackendFont.initFromData(library.backends[backend_idx], library, data) catch |err| switch (err) {
            backend_types[backend_idx].backend_error => return error.InvalidFont,
            else => |e| return e,
        };
    }
    errdefer inline for (&backend_fonts, backend_font_indices) |*font, backend_idx| {
        font.deinit(library.backends[backend_idx]);
    };

    return try library.font_pool.allocate(library.allocator, backend_fonts);
}

/// Unloads a previously loaded font.
pub fn unloadFont(library: *Library, handle: FontHandle) void {
    const backend_fonts = library.font_pool.getPtr(handle);

    inline for (0..backend_fonts.len) |idx| {
        backend_fonts[idx].deinit(library.backends[backend_font_indices[idx]]);
    }

    library.font_pool.free(handle);
}

pub fn getBackendFont(library: *Library, handle: FontHandle, comptime Backend: type) *Backend.Font {
    return &library.font_pool.getPtr(handle)[getBackendIndex(Backend)];
}

pub const GlyphRenderMode = enum(u8) {
    /// Monochrome black/white pixels.
    monochrome = 0,
    /// Grayscale pixels.
    grayscale = 1,
    /// Colored pixels. Required primarily for emoticons.
    color = 2,
    /// Grayscale pixels.
    /// Assumes a horizontal RGB subpixel-layout.
    /// Resulting texture has 3-times the regular width, unless `output_format` specifies otherwise.
    horizontal_subpixel = 3,
    /// Grayscale pixels.
    /// Assumes a vertical RGB subpixel-layout.
    /// Resulting texture has 3-times the regular height, unless `output_format` specifies otherwise.
    vertical_subpixel = 4,
};

pub const GlyphOutputFormat = enum(u8) {
    /// Monochromatic bitmap with 8 pixels per byte, with the left-most pixel being the MSB.
    /// Stride per row is always `@divCeil(width, 8)` bytes.
    monochrome_1bpp = 0,
    /// Grayscale bitmap with 1 pixel per byte.
    /// Stride per row is always `width` bytes.
    grayscale_8bpp = 1,
    /// RGB bitmap with 3 bytes per pixel.
    /// When `render_mode` is `.monochrome` or `.grayscale` or `.vertical_subpixel`, all 3 channels will contain the same value.
    /// When `render_mode` is `.horizontal_subpixel`, the 3 channels represent the 3 subpixel values.
    /// Stride per row is always `width * 3` bytes.
    rgb_24bpp = 2,
    /// RGBA bitmap with 4 bytes per pixel.
    /// When `render_mode` is `.monochrome` or `.grayscale` or `.vertical_subpixel`, all 4 channels will contain the same value.
    /// When `render_mode` is `.horizontal_subpixel`, the 3 color channels represent the 3 subpixel values.
    /// Stride per row is always `width * 4` bytes.
    rgba_32bpp = 3,
    /// Premultiplied RGBA bitmap with 4 bytes per pixel.
    /// When `render_mode` is `.monochrome` or `.grayscale` or `.vertical_subpixel`, all 4 channels will contain the same value.
    /// When `render_mode` is `.horizontal_subpixel`, the 3 color channels represent the 3 subpixel values.
    /// Stride per row is always `width * 4` bytes.
    rgba_premultiplied_32bpp = 4,
};

pub const GlyphOptions = extern struct {
    pub const subpixel_resolution = std.math.maxInt(u8) + 1;

    /// The ID of the glyph within the font.
    id: u32,
    /// The font which this glyph is using.
    font: FontHandle,
    /// The font size for the glyph, in points.
    size_pt: f32,

    /// X subpixel-position, mapped linearly to a range from 0 to 1.
    subpixel_x: u8,
    /// Y subpixel-position, mapped linearly to a range from 0 to 1.
    subpixel_y: u8,

    /// Controls if the glyph is hinted before rendering.
    hinting: bool = true,

    /// Determines how this glyph will be rendered
    render_mode: GlyphRenderMode = .grayscale,

    /// Determines how the resulting byte-buffer will be layed out.
    output_format: GlyphOutputFormat = .rgb_24bpp,
};

pub const GlyphColorMode = enum(u8) {
    /// Linear color space with regular alpha blending.
    linear = 0,
    /// Linear color space with per-component alpha blending.
    linear_subpixel = 1,
    /// sRGB color space with regular alpha blending.
    srgb = 2,
};

pub const GlyphTexture = extern struct {
    /// Width of the texture.
    width: u32,
    /// Height of the texture.
    height: u32,

    /// Signed X position offset for the texture.
    offset_x: i8,
    /// Signed Y position offset for the texture.
    offset_y: i8,

    /// Color mode which this glyph expects for rendering.
    color_mode: GlyphColorMode,

    /// Data describing the texture, with the binary format depending on the `output_format`.
    /// The pixels are layed out into `height` rows, with the stride depending on the `output_format`.
    data: [*]align(@alignOf(u32)) const u8,
    /// Length of the texture data.
    data_len: usize,
};

/// Renders the given glyph to a buffer.
/// The format of the output is based on the `render_mode` option.
/// Must be freed with `freeGlyphTexture`.
pub fn renderGlyph(library: *Library, options: GlyphOptions) Error!GlyphTexture {
    return library.getRenderBackend().renderGlyph(library, options) catch |err| switch (err) {
        RenderBackend.backend_error => return error.RenderGlyph,
        else => |e| return e,
    };
}

/// Frees a previously rendered glyph.
pub fn freeGlyph(library: *Library, texture: GlyphTexture) void {
    return library.getRenderBackend().freeGlyph(library, texture);
}

pub const Orientation = enum(u8) {
    horizontal = 0,
    vertical = 1,
};

pub const ShapedGlyph = extern struct {
    /// The ID of the glyph within the font.
    id: u32,
    /// The font which this glyph is using.
    font: FontHandle,
    /// The font size for this glyph, in points.
    size_pt: f32,

    /// X position of the glyph, with the top-left corner as the origin.
    position_x: f32,
    /// Y position of the glyph, with the top-left corner as the origin.
    position_y: f32,
};

pub const ShapeTextSegment = struct {
    /// The UTF-8 encoded text, which should be shaped.
    text: []const u8,

    /// The fonts which should be used, ordered from fallback to preferred.
    fonts: []const FontHandle,

    /// The font size for the text, in points.
    size_pt: f32,
};

pub const ShapeTextOptions = struct {
    /// Individual segments which represent make up the entire text.
    segments: []const ShapeTextSegment,

    /// Maximum line length for the layed out text, before wrapping to the next line.
    /// Represents width in `.horizontal` and height in `.vertical` orientation mode.
    max_line_length: f32 = std.math.floatMax(f32),

    /// Orientation for the text.
    orientation: Orientation = .horizontal,
};

/// Shapes the given text with the provided options and provides a list of glyph positions.
pub fn shapeTextUtf8(library: *Library, options: ShapeTextOptions) Error![]const ShapedGlyph {
    return library.getShapeBackend().shapeTextUtf8(library, options) catch |err| switch (err) {
        ShapeBackend.backend_error => return error.ShapeText,
        else => |e| return e,
    };
}

/// Frees previously shaped glyphs.
pub fn freeShape(library: *Library, glyphs: []const ShapedGlyph) void {
    library.getShapeBackend().freeShape(library, glyphs);
}

fn getSystemBackend(library: *Library) *SystemBackend {
    return &library.backends[getBackendIndex(SystemBackend)];
}
fn getRenderBackend(library: *Library) *RenderBackend {
    return &library.backends[getBackendIndex(RenderBackend)];
}
fn getShapeBackend(library: *Library) *ShapeBackend {
    return &library.backends[getBackendIndex(ShapeBackend)];
}
