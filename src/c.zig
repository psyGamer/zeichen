const std = @import("std");
const Zeichen = @import("lib.zig");

const log = std.log.scoped(.zeichen);

pub const zeichen_library = *align(@alignOf(usize)) opaque {};

/// Initializes the library.
/// Returns `true` if everything was successful, otherwise `false`.
pub export fn zeichen_init() ?zeichen_library {
    const zeichen = std.heap.c_allocator.create(Zeichen) catch |err| {
        log.err("Failed to allocate library handle: {t}", .{err});
        return null;
    };

    zeichen.* = Zeichen.init(.{ .allocator = std.heap.c_allocator }) catch |err| {
        log.err("Failed to initialize library: {t}", .{err});
        return null;
    };

    return @ptrCast(zeichen);
}

/// Deinitializes the library.
pub export fn zeichen_deinit(library: zeichen_library) void {
    const zeichen: *Zeichen = @ptrCast(library);

    zeichen.deinit();
    std.heap.c_allocator.destroy(zeichen);
}

/// Shapes the given text with the provided options and provides a list of glyph positions.
pub export fn zeichen_shape_text_utf8(text: [*]const u8, text_len: usize, options: *const Zeichen.ShapeTextOptions) void {
    _ = options; // autofix
    _ = text; // autofix
    _ = text_len; // autofix
}
