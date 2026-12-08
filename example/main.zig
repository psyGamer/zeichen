const std = @import("std");
const Zeichen = @import("zeichen");

pub const std_options: std.Options = .{
    .log_scope_levels = Zeichen.log_scope_levels,
};

pub fn main(init: std.process.Init) !void {
    var zeichen: Zeichen = try .init(init.gpa);
    defer zeichen.deinit();

    const font_data = try std.Io.Dir.cwd().readFileAlloc(init.io, "/usr/share/fonts/TTF/JetBrainsMonoNL-Regular.ttf", init.gpa, .unlimited);
    defer init.gpa.free(font_data);

    const font = try zeichen.loadFont(.{ .data = font_data });
    defer zeichen.unloadFont(font);

    const size = 12.0;
    const glyphs = try zeichen.shapeTextUtf8(.{
        .text = "Hallo Welt",
        .size_pt = size,
        .fonts = &.{font},
    });
    defer zeichen.freeShape(glyphs);

    for (glyphs) |glyph| {
        std.log.debug("- {}", .{glyph});
        const texture = try zeichen.renderGlyph(.{
            .id = glyph.id,
            .font = glyph.font,
            .size_pt = size,

            .subpixel_x = glyph.subpixel_x,
            .subpixel_y = glyph.subpixel_y,
        });
        defer zeichen.freeGlyph(texture);
        std.log.info("- {}", .{texture});
    }

    std.log.info("Hello from example", .{});
}
