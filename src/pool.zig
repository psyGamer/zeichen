const std = @import("std");

/// Pool which allows objects to easily associated with a respective handle.
pub fn Pool(comptime T: type) type {
    return struct {
        const Self = @This();

        pub const Handle = enum(u32) {
            none = std.math.maxInt(u32),
            _,
        };
        pub const Item = T;

        pub const empty: Self = .{
            .items = undefined,
            .free_list = undefined,
            .capacity = 0,
            .last_index = 0,
        };

        items: [*]T,
        free_list: [*]bool,

        capacity: u32,
        last_index: u32,

        /// Frees all allocated resources.
        pub fn deinit(pool: *Self, allocator: std.mem.Allocator) void {
            allocator.free(pool.items[0..pool.capacity]);
            allocator.free(pool.free_list[0..pool.capacity]);
        }

        /// Allocates a new slot inside the pool and provides a respective handle for it.
        pub fn allocate(pool: *Self, allocator: std.mem.Allocator, value: T) !Handle {
            const handle = try pool.allocateHandle(allocator);

            std.debug.assert(pool.free_list[@backingInt(handle)]);
            pool.items[@backingInt(handle)] = value;
            pool.free_list[@backingInt(handle)] = false;

            return handle;
        }
        /// Frees an item from the pool for a given handle.
        pub fn free(pool: *Self, handle: Handle) void {
            std.debug.assert(!pool.free_list[@backingInt(handle)]);
            pool.free_list[@backingInt(handle)] = true;
            pool.last_index = @backingInt(handle);
        }

        /// Retrieves the item associated with the handle.
        pub fn get(pool: *const Self, handle: Handle) T {
            std.debug.assert(!pool.free_list[@backingInt(handle)]);
            return pool.items[@backingInt(handle)];
        }
        /// Retrieves a pointer to the item associated with the handle.
        pub fn getPtr(pool: *const Self, handle: Handle) *T {
            std.debug.assert(!pool.free_list[@backingInt(handle)]);
            return &pool.items[@backingInt(handle)];
        }

        fn Iterator(kind: enum { handle, item, entry }) type {
            return struct {
                items: [*]T,
                free_list: [*]bool,

                capacity: u32,
                curr_index: u32,

                const Return = switch (kind) {
                    .handle => Handle,
                    .item => T,
                    .entry => struct { Handle, T },
                };

                pub fn next(iter: *@This()) ?Return {
                    while (iter.curr_index < iter.capacity) : (iter.curr_index += 1) {
                        if (!iter.free_list[iter.curr_index]) {
                            defer iter.curr_index += 1;

                            return switch (kind) {
                                .handle => @fromBackingInt(iter.curr_index),
                                .item => iter.items[iter.curr_index],
                                .entry => .{ @fromBackingInt(iter.curr_index), iter.items[iter.curr_index] },
                            };
                        }
                    }

                    return null;
                }
            };
        }

        /// Iterators over all valid handles in the pool
        pub fn handleIterator(pool: *const Self) Iterator(.handle) {
            return .{
                .items = pool.items,
                .free_list = pool.free_list,
                .capacity = pool.capacity,
                .curr_index = 0,
            };
        }
        /// Iterators over all valid items in the pool
        pub fn itemIterator(pool: *const Self) Iterator(.item) {
            return .{
                .items = pool.items,
                .free_list = pool.free_list,
                .capacity = pool.capacity,
                .curr_index = 0,
            };
        }
        /// Iterators over all valid entries in the pool
        pub fn entryIterator(pool: *const Self) Iterator(.entry) {
            return .{
                .items = pool.items,
                .free_list = pool.free_list,
                .capacity = pool.capacity,
                .curr_index = 0,
            };
        }

        fn allocateHandle(pool: *Self, allocator: std.mem.Allocator) !Handle {
            // Search for a free slot
            while (pool.last_index < pool.capacity) : (pool.last_index += 1) {
                if (pool.free_list[pool.last_index]) {
                    return @fromBackingInt(pool.last_index);
                }
            }

            // Allocate a new slot
            const new_capacity: u32 = @intCast(std.ArrayList(T).growCapacity(pool.capacity + 1));
            try pool.resize(allocator, new_capacity);

            return @fromBackingInt(pool.last_index);
        }

        fn resize(pool: *Self, allocator: std.mem.Allocator, new_capacity: u32) !void {
            // Use remap to avoid copying if possible,
            // otherwise create a new allocation and copy the old data over.
            const allocated_items = pool.items[0..pool.capacity];
            if (allocator.remap(allocated_items, new_capacity)) |new_items| {
                pool.items = new_items.ptr;
            } else {
                const new_memory = try allocator.alloc(T, new_capacity);
                @memcpy(new_memory[0..pool.capacity], allocated_items);
                pool.items = new_memory.ptr;
            }

            const allocated_free_list = pool.free_list[0..pool.capacity];
            if (allocator.remap(allocated_free_list, new_capacity)) |new_free_list| {
                pool.free_list = new_free_list.ptr;
            } else {
                const new_memory = try allocator.alloc(bool, new_capacity);
                @memcpy(new_memory[0..pool.capacity], allocated_free_list);
                @memset(new_memory[pool.capacity..new_capacity], true);
                pool.free_list = new_memory.ptr;
            }

            pool.capacity = new_capacity;
        }
    };
}
