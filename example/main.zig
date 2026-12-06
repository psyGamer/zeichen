const std = @import("std");
const zeichen = @import("zeichen");

pub fn main() void {
    _ = zeichen.zeichen_init();
    std.log.info("Hello from example", .{});
}
