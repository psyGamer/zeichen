const std = @import("std");
const build_options = @import("build-options");
const res = @import("res.zig");

const Pool = @import("pool.zig").Pool;

comptime {
    // Force exports to be evaluated
    _ = @import("c.zig");
}

const log_scope = .zeichen;
const log = std.log.scoped(log_scope);

const Library = @This();

const NullBackend = struct {};

/// Backend which is responsible for interacting with the system.
const SystemBackend = switch (build_options.system_backend) {
    .none => NullBackend,
};

/// Backend which is responsible for rendering glyphs.
const RenderBackend = switch (build_options.render_backend) {
    .none => NullBackend,
    .freetype => @import("backend/freetype.zig"),
};

/// Backend which is responsible for shaping text.
const ShapingBackend = switch (build_options.shaping_backend) {
    .none => NullBackend,
    .kb => @import("backend/kb.zig"),
};

const BackendInfo = struct {
    type: type,
    field_name: []const u8,
    human_name: []const u8,
};

/// List of all active backends.
pub const backends: []const BackendInfo = b: {
    var infos: []const BackendInfo = &.{};

    if (SystemBackend != NullBackend) {
        const info: BackendInfo = .{ .type = SystemBackend, .field_name = "system", .human_name = "system" };
        infos = infos ++ .{info};
    }
    if (RenderBackend != NullBackend) {
        const info: BackendInfo = .{ .type = RenderBackend, .field_name = "render", .human_name = "glyph rendering" };
        infos = infos ++ .{info};
    }
    if (ShapingBackend != NullBackend) {
        const info: BackendInfo = .{ .type = ShapingBackend, .field_name = "shaping", .human_name = "text shaping" };
        infos = infos ++ .{info};
    }

    break :b infos;
};

const BackendData = b: {
    var field_names: []const []const u8 = &.{};
    var field_types: []const type = &.{};

    for (backends) |backend| {
        field_names = field_names ++ .{backend.field_name};
        field_types = field_types ++ .{backend.type};
    }

    break :b @Struct(.auto, null, field_names, field_types, &@splat(.{}));
};

/// List of all log scopes used by the library
pub const log_scopes: []const @EnumLiteral() = b: {
    var scopes: []const @EnumLiteral() = &.{log_scope};

    for (backends) |backend| {
        if (@hasDecl(backend.type, "log_scope")) {
            scopes = scopes ++ .{backend.type.log_scope};
        }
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

const BackendFont = res.BackendResource("Font");
const FontPool = Pool(BackendFont);
pub const FontHandle = FontPool.Handle;

allocator: std.mem.Allocator,

/// Holdes the backend-specific data for all active backends.
backend_data: BackendData,

font_pool: FontPool,

pub const InitOptions = struct {
    /// Allocator used for all allocations within the library.
    /// External dependency libraries might use their own allocator.
    allocator: std.mem.Allocator,

    /// Precision to use for rendering glyphs at subpixel positions.
    /// Useful when caching glyph textures after rendering them.
    /// A value of `0` disables any rounding.
    glyph_subpixel_divisions: u8 = 4,
};

/// Initializes the library.
pub fn init(options: InitOptions) !Library {
    var library: Library = .{
        .allocator = options.allocator,
        .backend_data = undefined,
        .font_pool = .empty,
    };

    inline for (backends) |backend| {
        if (@hasDecl(backend.type, "init")) {
            @field(library.backend_data, backend.field_name) = try .init(options);
            log.info("Initialized {s} {s}", .{ backend.type.name, backend.human_name });
        } else {
            @field(library.backend_data, backend.field_name) = {};
        }
    }

    return library;
}
/// Deinitializes the library.
pub fn deinit(library: *Library) void {
    inline for (backends) |backend| {
        if (@hasDecl(backend.type, "deinit")) {
            @field(library.backend_data, backend.field_name).deinit();
            log.info("Deinitialized {s} {s}", .{ backend.type.name, backend.human_name });
        }
    }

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
    var font: BackendFont = undefined;

    inline for (@typeInfo(BackendFont).@"struct".field_names) |field_name| {
        @field(font, field_name) = try .initFromData(@field(library.backend_data, field_name), data);
    }

    return try library.font_pool.allocate(library.allocator, font);
}

/// Unloads a previously loaded font.
pub fn unloadFont(library: *Library, handle: FontHandle) void {
    var font = library.font_pool.get(handle);

    inline for (@typeInfo(BackendFont).@"struct".field_names) |field_name| {
        @field(font, field_name).deinit(@field(library.backend_data, field_name));
    }

    library.font_pool.free(handle);
}

// pub const GlyphOptions = struct {
//     /// The ID for the glyph inside the provided font,
//     id: u32,

//     /// The font whic this glyph belongs to.
//     font: FontHandle,

//     /// Fractional X subpixel-position from 0 to 1.
//     subpixel_x: f32,
//     /// Fractional Y subpixel-position from 0 to 1.
//     subpixel_y: f32,
// };

// /// Loads the given glyph from the font.
// /// Metadata will be cached until the font is unloaded.
// /// `unloadGlyph` should be called once the applicated has stored the rendered texture.
// pub fn loadGlyph(library: *Library, options: GlyphOptions) void {
//     if (!@hasDecl(RenderBackend, "loadGlyph")) {
//         return error.NotSupportedByBackend;
//     }
//     _ = options; // autofix
//     _ = library; // autofix
// }

// pub fn unloadGlyph(library: *Library) void {
//     if (!@hasDecl(RenderBackend, "unloadGlyph")) {
//         return error.NotSupportedByBackend;
//     }
//     _ = library; // autofix
// }

pub const Orientation = enum(u8) {
    horizontal,
    vertical,
};

pub const ShapedGlyph = extern struct {
    pub const subpixel_resolution = std.math.maxInt(u8) + 1;

    /// X offset of the glyph from the top-left corner.
    offset_x: u16,
    /// Y offset of the glyph from the top-left corner.
    offset_y: u16,

    /// X subpixel-position, mapped linearly to a range from 0 to 1.
    subpixel_x: u8,
    /// Y subpixel-position, mapped linearly to a range from 0 to 1.
    subpixel_y: u8,

    /// The font which this glyph is using.
    font: FontHandle,
    /// The ID of the glyph within the font.
    id: u32,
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
    /// The UTF8 text which should be shaped.
    text: []const u8,

    /// The size of the text.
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
pub fn shapeTextUtf8(library: Library, options: ShapeTextOptions) ![]const ShapedGlyph {
    if (!@hasDecl(ShapingBackend, "shapeTextUtf8")) {
        return error.NotSupportedByBackend;
    }

    return library.backend_data.shaping.shapeTextUtf8(library, options);
}
