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
const backends: []const BackendInfo = b: {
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

fn BackendResource(comptime name: []const u8) type {
    var field_names: []const []const u8 = &.{};
    var field_types: []const type = &.{};

    for (backends) |backend| {
        if (@hasDecl(backend.type, name)) {
            field_names = field_names ++ .{backend.field_name};
            field_types = field_types ++ .{@field(backend.type, name)};
        }
    }

    return @Struct(.auto, null, field_names, field_types, &@splat(.{}));
}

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

const BackendFont = BackendResource("Font");
const FontPool = Pool(BackendFont);
pub const FontHandle = FontPool.Handle;

/// Allocator used for all allocations within the library.
/// External dependency libraries might use their own allocator.
allocator: std.mem.Allocator,

/// Holdes the backend-specific data for all active backends.
backend_data: BackendData,

font_pool: FontPool,

/// Initializes the library.
pub fn init(allocator: std.mem.Allocator) !Library {
    var library: Library = .{
        .allocator = allocator,
        .backend_data = undefined,
        .font_pool = .empty,
    };

    inline for (backends) |backend| {
        if (@hasDecl(backend.type, "init")) {
            @field(library.backend_data, backend.field_name) = try .init(library.allocator);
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

pub fn loadFontFromData(library: *Library, data: []const u8) !FontHandle {
    var font: BackendFont = undefined;

    inline for (@typeInfo(BackendFont).@"struct".field_names) |field_name| {
        @field(font, field_name) = try .initFromData(@field(library.backend_data, field_name), data);
    }

    return try library.font_pool.allocate(library.allocator, font);
}

pub fn unloadFont(library: *Library, handle: FontHandle) void {
    var font = library.font_pool.get(handle);

    inline for (@typeInfo(BackendFont).@"struct".field_names) |field_name| {
        @field(font, field_name).deinit(@field(library.backend_data, field_name));
    }

    library.font_pool.free(handle);
}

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
pub fn shapeTextUtf8(text: []const u8, options: *const ShapeTextOptions) void {
    _ = text; // autofix
    _ = options; // autofix
}
