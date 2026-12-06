const std = @import("std");
const lib = @import("lib.zig");

const log = std.log.scoped(.zeichen);

/// Initializes the library.
/// Returns `true` if everything was successful, otherwise `false`.
pub export fn zeichen_init() bool {
    lib.init() catch |err| {
        log.err("Failed to initialize: {t}", .{err});
        return false;
    };

    return true;
}

/// Deinitializes the library.
pub export fn zeichen_deinit() void {
    lib.deinit();
}

/// Shapes the given text with the provided options and provides a list of glyph positions.
pub export fn zeichen_shape_text_utf8(text: [*]const u8, text_len: usize, options: *const lib.ShapeTextOptions) void {
    _ = options; // autofix
    _ = text; // autofix
    _ = text_len; // autofix
}
