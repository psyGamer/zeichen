const std = @import("std");
const zeichen = @import("zeichen");

pub const std_options: std.Options = .{
    .log_scope_levels = zeichen.log_scope_levels,
};

pub fn main() !void {
    try zeichen.init();
    defer zeichen.deinit();

    std.log.info("Hello from example", .{});
}
