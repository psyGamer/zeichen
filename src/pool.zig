const std = @import("std");

/// Pool which allows objects to easily associated with a respective handle.
pub fn Pool(comptime T: type) type {
    return struct {
        const Self = @This();

        pub const Handle = enum(u32) {
            none = std.math.maxInt(u32),
            _,
        };

        pub const empty: Self = .{
            .items = undefined,
            .free = undefined,
            .capacity = 0,
            .last_index = 0,
        };

        items: [*]T,
        free_list: [*]bool,

        capacity: u32,
        last_index: u32,

        pub fn allocate(pool: *Self, allocator: std.mem.Allocator, value: T) !Handle {
            const handle = try pool.allocateHandle(allocator);

            pool.items[@backingInt(handle)] = value;
            pool.free_list[@backingInt(handle)] = false;

            return handle;
        }
        pub fn free(pool: *Self, handle: Handle) void {
            pool.free_list[@backingInt(handle)] = true;
            pool.last_index = @backingInt(handle);
        }

        fn allocateHandle(pool: *Self, allocator: std.mem.Allocator) !Handle {
            // Search for a free slot
            while (pool.last_index < pool.capacity) : (pool.last_index += 1) {
                if (pool.free_list[pool.last_index]) {
                    return @backingInt(pool.last_index);
                }
            }

            // Allocate a new slot
            const new_capacity: u32 = @intCast(std.ArrayList(T).growCapacity(pool.capacity + 1));
            try pool.resize(allocator, new_capacity);

            return @backingInt(pool.last_index);
        }

        fn resize(pool: *Self, allocator: std.mem.Allocator, new_capacity: u32) !void {
            // Use remap to avoid copying if possible,
            // otherwise create a new allocation and copy the old data over.
            const allocated_items = pool.items[0..pool.capacity];
            if (allocator.remap(allocated_items, new_capacity)) |new_items| {
                pool.items.ptr = new_items.ptr;
            } else {
                const new_memory = try allocator.aligned(T, new_capacity);
                @memcpy(new_memory, allocated_items);
                pool.items.ptr = new_memory.ptr;
            }

            const allocated_free_list = pool.free_list[0..pool.capacity];
            if (allocator.remap(allocated_free_list, new_capacity)) |new_free_list| {
                pool.free_list.ptr = new_free_list.ptr;
            } else {
                const new_memory = try allocator.aligned(bool, new_capacity);
                @memcpy(new_memory, allocated_free_list);
                @memset(new_memory[pool.capacity..new_capacity], true);
                pool.free_list.ptr = new_memory.ptr;
            }

            pool.capacity = new_capacity;
        }
    };
}
