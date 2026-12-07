const std = @import("std");
const c = @import("kb");

pub const name = "kb_text_shape";
pub const log_scope = .zeichen_kb;

const log = std.log.scoped(log_scope);

const Backend = @This();

pub const Font = struct {
    handle: c.kbts_font,
    info: c.kbts_font_info2_2,

    pub fn initFromData(backend: Backend, data: []const u8) !Font {
        var font: Font = undefined;

        // TODO: Support face indices
        font.handle = c.kbts_FontFromMemory(@constCast(data.ptr), @intCast(data.len), 0, kbAllocator, backend.allocator_data);
        if (c.kbts_FontIsValid(&font.handle) == 0) {
            try checkLoadFont(font.handle.Error);
        }

        font.info.Base.Size = @sizeOf(c.kbts_font_info2_2);
        c.kbts_GetFontInfo2(&font.handle, @ptrCast(&font.info));

        return font;
    }

    pub fn deinit(font: *Font, _: Backend) void {
        c.kbts_FreeFont(&font.handle);
    }
};

allocator_data: *std.mem.Allocator,

pub fn init(allocator: std.mem.Allocator) !Backend {
    const allocator_data = try allocator.create(std.mem.Allocator);
    allocator_data.* = allocator;

    return .{ .allocator_data = allocator_data };
}

pub fn deinit(backend: Backend) void {
    const allocator = backend.allocator_data.*;

    allocator.destroy(backend.allocator_data);
}

fn kbAllocator(userdata: ?*anyopaque, operation: ?*c.kbts_allocator_op) callconv(.c) void {
    const allocator: *std.mem.Allocator = @ptrCast(@alignCast(userdata));
    const op = operation orelse return;

    // Since the free operation does not provide a size, we have to store it inside the allocation
    const SizeInt = usize;
    switch (op.Kind) {
        c.KBTS_ALLOCATOR_OP_KIND_ALLOCATE => {
            const alloc_size = @sizeOf(SizeInt) + op.unnamed_0.Allocate.Size;
            if (allocator.alloc(u8, alloc_size)) |mem| {
                const size: *align(@alignOf(u8)) SizeInt = @ptrCast(mem.ptr);
                size.* = alloc_size;
                op.unnamed_0.Allocate.Pointer = mem.ptr + @sizeOf(SizeInt);
            } else |_| {
                op.unnamed_0.Allocate.Pointer = null;
            }
        },
        c.KBTS_ALLOCATOR_OP_KIND_FREE => {
            if (op.unnamed_0.Free.Pointer) |ptr| {
                const data: [*]const u8 = @as([*]const u8, @ptrCast(ptr)) - @sizeOf(SizeInt);
                const size: *align(@alignOf(u8)) const SizeInt = @ptrCast(data);
                const mem = data[0..size.*];
                allocator.free(mem);
            }
        },
        else => {},
    }
}

inline fn checkLoadFont(err: c.kbts_load_font_error) LoadFontError!void {
    if (err == c.KBTS_LOAD_FONT_ERROR_NONE) {
        @branchHint(.likely);
        return;
    }

    return switch (err) {
        c.KBTS_LOAD_FONT_ERROR_NEED_TO_CREATE_BLOB => error.NeedToCreateBlob,
        c.KBTS_LOAD_FONT_ERROR_INVALID_FONT => error.InvalidFont,
        c.KBTS_LOAD_FONT_ERROR_OUT_OF_MEMORY => error.OutOfMemory,
        c.KBTS_LOAD_FONT_ERROR_COULD_NOT_OPEN_FILE => error.CouldNotOpenFile,
        c.KBTS_LOAD_FONT_ERROR_READ_ERROR => error.ReadError,
        else => error.LoadFont,
    };
}

const LoadFontError = error{
    NeedToCreateBlob,
    InvalidFont,
    OutOfMemory,
    CouldNotOpenFile,
    ReadError,

    // Generic error
    LoadFont,
};
