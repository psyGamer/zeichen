const std = @import("std");
const Zeichen = @import("zeichen");

pub const std_options: std.Options = .{
    .log_scope_levels = Zeichen.log_scope_levels,
};

pub fn main(init: std.process.Init) !void {
    var zeichen: Zeichen = try .init(.{
        .allocator = init.gpa,
    });
    defer zeichen.deinit();

    const font_data = try std.Io.Dir.cwd().readFileAlloc(init.io, "/usr/share/fonts/TTF/JetBrainsMonoNL-Regular.ttf", init.gpa, .unlimited);
    defer init.gpa.free(font_data);

    const font = try zeichen.loadFontFromData(font_data);
    defer zeichen.unloadFont(font);

    const glyphs = try zeichen.shapeTextUtf8(.{
        .text = "Hallo Welt",
        .size = .{ .points = 12.0 },
        .fonts = &.{font},
    });
    defer init.gpa.free(glyphs);

    for (glyphs) |glyph| {
        std.log.debug("- {}", .{glyph});
    }

    std.log.info("Hello from example", .{});
}
