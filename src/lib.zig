const std = @import("std");
const build_options = @import("build-options");

const Pool = @import("pool.zig").Pool;

comptime {
    // Force exports to be evaluated
    _ = @import("c.zig");
}

const log_scope = .zeichen;
const log = std.log.scoped(log_scope);

/// Backend which is responsible for interacting with the system.
const system_backend = switch (build_options.system_backend) {
    .none => struct {},
};

/// Backend which is responsible for rendering glyphs.
const render_backend = switch (build_options.render_backend) {
    .none => struct {},
    .freetype => @import("backend/freetype.zig"),
};

/// Backend which is responsible for shaping text.
const shaping_backend = switch (build_options.shaping_backend) {
    .none => struct {},
    .kb => @import("backend/kb.zig"),
};

const std_options: std.Options = .{
    .log_level = switch (build_options.log_level) {
        .err => .err,
        .warn => .warn,
        .info => .info,
        .debug => .debug,
    },
};

fn BackendResource(comptime name: []const u8) type {
    const SystemType = if (@hasDecl(system_backend, name)) @field(system_backend, name) else void;
    const RenderType = if (@hasDecl(render_backend, name)) @field(render_backend, name) else void;
    const ShapingType = if (@hasDecl(shaping_backend, name)) @field(shaping_backend, name) else void;

    return struct {
        system: SystemType,
        render: RenderType,
        shaping: ShapingType,
    };
}

const BackendFont = BackendResource("Font");
const FontHandle = @TypeOf(font_pool).Handle;
var font_pool: Pool(BackendFont) = .empty;

/// List of all log scopes used by the library
pub const log_scopes: []const @EnumLiteral() = b: {
    var scopes: []const @EnumLiteral() = &.{log_scope};

    if (@hasDecl(system_backend, "log_scope"))
        scopes = scopes ++ .{system_backend.log_scope};
    if (@hasDecl(render_backend, "log_scope"))
        scopes = scopes ++ .{render_backend.log_scope};
    if (@hasDecl(shaping_backend, "log_scope"))
        scopes = scopes ++ .{shaping_backend.log_scope};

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

/// Initializes the library.
pub fn init() !void {
    if (@hasDecl(system_backend, "init")) {
        try system_backend.init();
        log.info("Initialized {s} system backend", .{system_backend.name});
    }

    if (@hasDecl(render_backend, "init")) {
        try render_backend.init();
        log.info("Initialized {s} glyph rendering backend", .{render_backend.name});
    }

    if (@hasDecl(shaping_backend, "init")) {
        try shaping_backend.init();
        log.info("Initialized {s} text shaping backend", .{shaping_backend.name});
    }
}
/// Deinitializes the library.
pub fn deinit() void {
    if (@hasDecl(shaping_backend, "deinit")) {
        shaping_backend.deinit();
        log.info("Deinitialized {s} text shaping backend", .{shaping_backend.name});
    }

    if (@hasDecl(render_backend, "deinit")) {
        render_backend.deinit();
        log.info("Deinitialized {s} glyph rendering backend", .{render_backend.name});
    }

    if (@hasDecl(system_backend, "deinit")) {
        system_backend.deinit();
        log.info("Deinitialized {s} system backend", .{system_backend.name});
    }
}

pub fn loadFont(allocator: std.mem.Allocator, data: []const u8) !FontHandle {
    const value: BackendFont = .{
        .system = try .load(data),
        .render = try .load(data),
        .shaping = try .load(data),
    };

    try font_pool.allocate(allocator, value);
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
