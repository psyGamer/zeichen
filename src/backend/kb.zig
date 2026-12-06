const std = @import("std");
const c = @import("kb");

pub const name = "kb_text_shape";
pub const log_scope = .zeichen_kb;

const log = std.log.scoped(log_scope);

pub const Font = struct {};

pub fn init() !void {}

pub fn deinit() void {}
