const std = @import("std");
const builtin = @import("builtin");

const swift_source = @embedFile("swiftui_app.swift");

const swift_source_file = "swiftui_gui_main.swift";
const swift_binary_file = "swiftui_gui_app";

fn writeSwiftUiSource() !void {
    const cwd = std.fs.cwd();

    var file = try cwd.createFile(swift_source_file, .{ .truncate = true });
    defer file.close();

    try file.writeAll(swift_source);
}

fn getInstallLibDir(allocator: std.mem.Allocator) ![]u8 {
    const self_path = try std.fs.selfExePathAlloc(allocator);
    defer allocator.free(self_path);

    const exe_dir = std.fs.path.dirname(self_path) orelse return error.InvalidExecutablePath;
    return std.fs.path.join(allocator, &.{ exe_dir, "..", "lib" });
}

fn getInstallIncludeDir(allocator: std.mem.Allocator) ![]u8 {
    const self_path = try std.fs.selfExePathAlloc(allocator);
    defer allocator.free(self_path);

    const exe_dir = std.fs.path.dirname(self_path) orelse return error.InvalidExecutablePath;
    return std.fs.path.join(allocator, &.{ exe_dir, "..", "include" });
}

fn compileSwiftUiApp(allocator: std.mem.Allocator, lib_dir: []const u8, include_dir: []const u8) !void {
    var args: std.ArrayList([]const u8) = .empty;
    defer args.deinit(allocator);

    try args.appendSlice(allocator, &.{
        "xcrun",
        "swiftc",
        "-parse-as-library",
        swift_source_file,
        "-I",
        include_dir,
        "-L",
        lib_dir,
        "-lzig_image_ops",
        "-Xlinker",
        "-rpath",
        "-Xlinker",
        lib_dir,
        "-o",
        swift_binary_file,
    });

    var child = std.process.Child.init(args.items, allocator);
    child.stdin_behavior = .Ignore;
    child.stdout_behavior = .Inherit;
    child.stderr_behavior = .Inherit;

    const term = try child.spawnAndWait();
    switch (term) {
        .Exited => |code| {
            if (code != 0) return error.SwiftUiCompileFailed;
        },
        else => return error.SwiftUiCompileFailed,
    }
}

fn runSwiftUiApp(allocator: std.mem.Allocator) !void {
    var child = std.process.Child.init(&.{"./" ++ swift_binary_file}, allocator);
    child.stdin_behavior = .Inherit;
    child.stdout_behavior = .Inherit;
    child.stderr_behavior = .Inherit;

    const term = try child.spawnAndWait();
    switch (term) {
        .Exited => |code| {
            if (code != 0) return error.SwiftUiAppFailed;
        },
        else => return error.SwiftUiAppFailed,
    }
}

pub fn main() !void {
    if (builtin.os.tag != .macos) {
        std.log.err("SwiftUI is only available on macOS for this project.", .{});
        return;
    }

    const allocator = std.heap.page_allocator;
    const lib_dir = try getInstallLibDir(allocator);
    defer allocator.free(lib_dir);
    const include_dir = try getInstallIncludeDir(allocator);
    defer allocator.free(include_dir);

    try writeSwiftUiSource();
    try compileSwiftUiApp(allocator, lib_dir, include_dir);
    try runSwiftUiApp(allocator);
}
