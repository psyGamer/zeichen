const backends = @import("lib.zig").backends;

pub fn BackendResource(comptime name: []const u8) type {
    var field_names: []const []const u8 = &.{};
    var field_types: []const type = &.{};

    for (backends) |backend| {
        if (@hasDecl(backend.type, name)) {
            field_names = field_names ++ .{backend.field_name};
            field_types = field_types ++ .{@field(backend.type, name)};
        }
    }

    return @Struct(.auto, null, field_names, field_types, &@splat(.{}));
}

const BackendPoolKind = enum { font };

/// Provides a backend with its structure for a resource.
pub fn getBackendResource(value: anytype, comptime pool_kind: @EnumLiteral(), comptime Backend: type, handle: GetBackendPool(@TypeOf(value), pool_kind).Handle) *GetBackendPoolType(@TypeOf(value), pool_kind, Backend) {
    const backend_pool = @field(value, @tagName(pool_kind) ++ "_pool");
    const backend_item = backend_pool.getPtr(handle);

    inline for (backends) |backend| {
        if (backend.type == Backend) {
            return &@field(backend_item, backend.field_name);
        }
    }

    unreachable;
}

fn GetBackendPool(comptime T: type, comptime pool_kind: @EnumLiteral()) type {
    return @TypeOf(@field(@as(T, undefined), @tagName(pool_kind) ++ "_pool"));
}
fn GetBackendPoolType(comptime T: type, comptime pool_kind: @EnumLiteral(), comptime Backend: type) type {
    const BackendPool = GetBackendPool(T, pool_kind);

    for (backends) |backend| {
        if (backend.type == Backend) {
            return @TypeOf(@field(@as(BackendPool.Item, undefined), backend.field_name));
        }
    }

    unreachable;
}
