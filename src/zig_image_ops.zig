const std = @import("std");
const zigimg = @import("zigimg");

fn writeError(err_buf: ?[*]u8, err_buf_len: usize, msg: []const u8) void {
    if (err_buf == null or err_buf_len == 0) return;

    const dst = err_buf.?[0..err_buf_len];
    const n = @min(dst.len - 1, msg.len);
    @memcpy(dst[0..n], msg[0..n]);
    dst[n] = 0;
}

fn clampU8(v: f32) u8 {
    const clamped = @max(0.0, @min(255.0, v));
    return @intFromFloat(clamped);
}

fn adjustRgbaPixelsInPlace(
    pixels: []u8,
    red_gain: f32,
    green_gain: f32,
    blue_gain: f32,
    opacity: f32,
) !void {
    if (pixels.len % 4 != 0) return error.InvalidPixelBuffer;

    var i: usize = 0;
    while (i + 3 < pixels.len) : (i += 4) {
        pixels[i + 0] = clampU8(@as(f32, @floatFromInt(pixels[i + 0])) * red_gain);
        pixels[i + 1] = clampU8(@as(f32, @floatFromInt(pixels[i + 1])) * green_gain);
        pixels[i + 2] = clampU8(@as(f32, @floatFromInt(pixels[i + 2])) * blue_gain);
        pixels[i + 3] = clampU8(@as(f32, @floatFromInt(pixels[i + 3])) * opacity);
    }
}

fn writeImageToPng(allocator: std.mem.Allocator, image: zigimg.Image, output_path: []const u8) !void {
    var cap: usize = @max(image.imageByteSize() + 4096, 64 * 1024);
    var encoded: []u8 = &.{};
    var out_buf: []u8 = &.{};
    defer if (out_buf.len > 0) allocator.free(out_buf);

    while (true) {
        if (out_buf.len > 0) allocator.free(out_buf);
        out_buf = try allocator.alloc(u8, cap);

        encoded = image.writeToMemory(allocator, out_buf, .{ .png = .{} }) catch |err| switch (err) {
            error.Unseekable, error.NoSpaceLeft => {
                cap *= 2;
                continue;
            },
            else => return err,
        };
        break;
    }

    var out_file = try std.fs.cwd().createFile(output_path, .{ .truncate = true });
    defer out_file.close();
    try out_file.writeAll(encoded);
}

fn loadPngAsRgba32(allocator: std.mem.Allocator, input_path: []const u8) !zigimg.Image {
    const input_bytes = try std.fs.cwd().readFileAlloc(allocator, input_path, std.math.maxInt(usize));
    defer allocator.free(input_bytes);

    var image = try zigimg.Image.fromMemory(allocator, input_bytes);
    try image.convert(allocator, .rgba32);
    return image;
}

fn convertToBlackAndWhite(allocator: std.mem.Allocator, input_path: []const u8, output_path: []const u8) !void {
    var image = try loadPngAsRgba32(allocator, input_path);
    defer image.deinit(allocator);

    for (image.pixels.rgba32) |*px| {
        const r: u32 = px.r;
        const g: u32 = px.g;
        const b: u32 = px.b;
        const gray: u8 = @intCast((299 * r + 587 * g + 114 * b + 500) / 1000);
        px.r = gray;
        px.g = gray;
        px.b = gray;
    }

    try writeImageToPng(allocator, image, output_path);
}

fn adjustRgba(
    allocator: std.mem.Allocator,
    input_path: []const u8,
    output_path: []const u8,
    red_gain: f32,
    green_gain: f32,
    blue_gain: f32,
    opacity: f32,
) !void {
    var image = try loadPngAsRgba32(allocator, input_path);
    defer image.deinit(allocator);

    for (image.pixels.rgba32) |*px| {
        px.r = clampU8(@as(f32, @floatFromInt(px.r)) * red_gain);
        px.g = clampU8(@as(f32, @floatFromInt(px.g)) * green_gain);
        px.b = clampU8(@as(f32, @floatFromInt(px.b)) * blue_gain);
        px.a = clampU8(@as(f32, @floatFromInt(px.a)) * opacity);
    }

    try writeImageToPng(allocator, image, output_path);
}

pub export fn zig_adjust_rgba_inplace(
    pixels_ptr: [*]u8,
    pixels_len: usize,
    red_gain: f32,
    green_gain: f32,
    blue_gain: f32,
    opacity: f32,
    err_buf: ?[*]u8,
    err_buf_len: usize,
) callconv(.c) c_int {
    const pixels = pixels_ptr[0..pixels_len];

    adjustRgbaPixelsInPlace(pixels, red_gain, green_gain, blue_gain, opacity) catch |err| {
        var msg_buf: [256]u8 = undefined;
        const msg = std.fmt.bufPrint(&msg_buf, "{s}", .{@errorName(err)}) catch "in-place adjustment failed";
        writeError(err_buf, err_buf_len, msg);
        return 1;
    };

    writeError(err_buf, err_buf_len, "");
    return 0;
}

pub export fn zig_convert_bw(
    input_path_z: [*:0]const u8,
    output_path_z: [*:0]const u8,
    err_buf: ?[*]u8,
    err_buf_len: usize,
) callconv(.c) c_int {
    const allocator = std.heap.page_allocator;
    const input_path = std.mem.span(input_path_z);
    const output_path = std.mem.span(output_path_z);

    convertToBlackAndWhite(allocator, input_path, output_path) catch |err| {
        var msg_buf: [256]u8 = undefined;
        const msg = std.fmt.bufPrint(&msg_buf, "{s}", .{@errorName(err)}) catch "conversion failed";
        writeError(err_buf, err_buf_len, msg);
        return 1;
    };

    writeError(err_buf, err_buf_len, "");
    return 0;
}

pub export fn zig_adjust_rgba(
    input_path_z: [*:0]const u8,
    output_path_z: [*:0]const u8,
    red_gain: f32,
    green_gain: f32,
    blue_gain: f32,
    opacity: f32,
    err_buf: ?[*]u8,
    err_buf_len: usize,
) callconv(.c) c_int {
    const allocator = std.heap.page_allocator;
    const input_path = std.mem.span(input_path_z);
    const output_path = std.mem.span(output_path_z);

    adjustRgba(allocator, input_path, output_path, red_gain, green_gain, blue_gain, opacity) catch |err| {
        var msg_buf: [256]u8 = undefined;
        const msg = std.fmt.bufPrint(&msg_buf, "{s}", .{@errorName(err)}) catch "adjustment failed";
        writeError(err_buf, err_buf_len, msg);
        return 1;
    };

    writeError(err_buf, err_buf_len, "");
    return 0;
}
