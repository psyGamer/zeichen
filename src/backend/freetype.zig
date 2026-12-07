const std = @import("std");
const c = @import("freetype");
const Library = @import("../lib.zig");
const res = @import("../res.zig");

pub const name = "FreeType";
pub const log_scope = .zeichen_freetype;

const log = std.log.scoped(log_scope);

const Backend = @This();

pub const Font = struct {
    handle: c.FT_Face,

    pub fn initFromData(backend: Backend, data: []const u8) !Font {
        var handle: c.FT_Face = undefined;
        // TODO: Support face indices
        try check(c.FT_New_Memory_Face(backend.library, data.ptr, @intCast(data.len), 0, &handle), "create face from memory");

        return .{ .handle = handle };
    }

    pub fn deinit(font: *Font, _: Backend) void {
        check(c.FT_Done_Face(font.handle), "destroy face") catch {};
    }

    pub fn loadGlyph(font: *Font, options: Library.GlyphOptions) void {
        _ = options; // autofix
        _ = font; // autofix
    }
};

library: c.FT_Library,

glyph_subpixel_divisions: u32,

pub fn init(options: Library.InitOptions) !Backend {
    var library: c.FT_Library = undefined;
    try check(c.FT_Init_FreeType(&library), "initialize library");

    return .{
        .library = library,
        .glyph_subpixel_divisions = options.glyph_subpixel_divisions,
    };
}

pub fn deinit(backend: *Backend) void {
    check(c.FT_Done_FreeType(backend.library), "deinitialize library") catch {};
}

pub fn loadGlyph(backend: Backend, library: *Library, options: Library.GlyphOptions) void {
    _ = backend; // autofix

    const font = res.getBackendResource(library, .font, Backend, options.font);
    _ = font; // autofix
}

inline fn check(err: c.FT_Error, desc: []const u8) !void {
    if (err == c.FT_Err_Ok) {
        @branchHint(.likely);
        return;
    }

    log.err("Failed to {s}: {s}", .{ desc, std.mem.span(c.FT_Error_String(err)) });
    return error.FreeTypeBackend;
}
